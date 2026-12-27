#include "FeriaBrowserPolicy.h"

#include <QCryptographicHash>
#include <QDesktopServices>
#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>
#include <QPointer>
#include <QQuickItem>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QScopedValueRollback>
#include <QScopeGuard>
#include <QSet>

#ifdef Q_OS_WIN
#include <QtCore/qt_windows.h>
#include <shlobj.h>
#include <shobjidl.h>
#endif

namespace {
bool validDownloadLeaf(const QString &name)
{
    if (name.isEmpty() || name.size() > 255 || name.endsWith('.') || name.back().isSpace()
        || name.contains('/') || name.contains('\\') || name.contains(':')) return false;
    for (const QChar c : name) {
        const auto u = c.unicode();
        // Reject direction overrides and isolates, not non-Latin titles.
        if (c.category() == QChar::Other_Control || u == 0x061c || u == 0x200e || u == 0x200f
            || (u >= 0x2028 && u <= 0x202e) || (u >= 0x2066 && u <= 0x2069)) return false;
    }
#ifdef Q_OS_WIN
    static const QRegularExpression device(QStringLiteral(
        "^(?:CON|PRN|AUX|NUL|(?:COM|LPT)[1-9\u00b9\u00b2\u00b3])$"),
        QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression forbidden(QStringLiteral(R"([<>"|?*])"));
    if (name.contains(forbidden)) return false;
    if (device.match(name.section('.', 0, 0).trimmed()).hasMatch()) return false;
#endif
    return true;
}

bool needsDownloadReview(const QString &name, const QString &type)
{
    // Local file-type warnings. Neither a scan nor a reputation verdict.
    static const QSet<QString> extensions{
        "exe", "com", "scr", "pif", "cpl", "dll", "sys", "msi", "msp", "mst", "msix", "appx",
        "appinstaller", "msixbundle", "appxbundle", "gadget", "jar", "jnlp", "apk", "aab",
        "dmg", "pkg", "mpkg", "app", "deb", "rpm", "appimage", "run", "desktop", "flatpak",
        "iso", "img", "vhd", "vhdx", "bat", "cmd", "ps1", "psm1", "psd1", "sh", "bash", "zsh",
        "py", "pyw", "pl", "rb", "shb", "sct", "website", "library-ms", "search-ms",
        "command", "workflow", "scpt", "vbs", "vbe", "js", "mjs", "jse", "wsf", "wsh", "hta",
        "lnk", "url", "scf", "reg", "inf", "msc", "chm", "crx", "xpi", "docm", "xlsm", "pptm"
    };
    static const QSet<QString> mediaTypes{
        "application/x-msdownload", "application/x-msdos-program", "application/x-msi",
        "application/vnd.microsoft.portable-executable", "application/x-executable",
        "application/x-sh", "application/x-shellscript", "application/x-desktop",
        "application/java-archive", "application/vnd.android.package-archive",
        "application/x-apple-diskimage", "application/javascript", "text/javascript"
    };
    return extensions.contains(QFileInfo(name).suffix().toLower()) || mediaTypes.contains(type);
}
} // namespace

QVariantMap FeriaBrowserPolicy::downloadReview(const QString &name, const QString &mediaType, const QUrl &source) const
{
    if (!validDownloadLeaf(name)) return {{"blocked", true}};
    const auto type = mediaType.section(';', 0, 0).trimmed().toLower();
    if (!needsDownloadReview(name, type)) return {};
    QUrl origin = source.scheme() == QStringLiteral("blob") ? QUrl(source.path()) : source;
    if (origin.scheme() != QStringLiteral("http") && origin.scheme() != QStringLiteral("https")) origin.clear();
    origin = origin.adjusted(QUrl::RemoveUserInfo | QUrl::RemovePath | QUrl::RemoveQuery | QUrl::RemoveFragment);
    return {{"review", true}, {"name", name}, {"type", type.left(128)},
            // Bind retries to this resource, including any query, without
            // keeping a possibly signed URL in the consent prompt.
            {"resource", QString::fromLatin1(QCryptographicHash::hash(source.toEncoded(), QCryptographicHash::Sha256).toHex())},
            {"source", origin.toString(QUrl::FullyEncoded)},
            {"nativePicker", qobject_cast<QGuiApplication *>(QCoreApplication::instance())
                             && QGuiApplication::platformName() == QStringLiteral("windows")}};
}

bool FeriaBrowserPolicy::localFileName(const QString &path)
{
    // Receipts can outlive the file. Keep the shell away from URLs, device
    // paths, alternate data streams, ambiguous names and network shares.
    if (path.isEmpty() || path.size() > 8192 || path.contains(QChar::Null)
        || path.startsWith("//") || path.endsWith('/') || !QDir::isAbsolutePath(path)
        || QDir::cleanPath(path) != path)
        return false;
#ifdef Q_OS_WIN
    static const QRegularExpression drive(QStringLiteral(R"(^[a-zA-Z]:/[^:]*$)"));
    if (!drive.match(path).hasMatch()) return false;
#endif
    for (const QChar c : path) {
        if (c.category() == QChar::Other_Control || c.direction() == QChar::DirRLO
            || c.direction() == QChar::DirLRO)
            return false;
    }
    return validDownloadLeaf(QFileInfo(path).fileName());
}

QString FeriaBrowserPolicy::availableDownloadName(const QString &directory, const QString &name,
                                                 const QStringList &activePaths, bool explicitPath) const
{
    const QDir folder(QDir::fromNativeSeparators(directory));
    if (directory.isEmpty() || name.isEmpty() || name.contains('/') || name.contains('\\')
        || !localFileName(folder.filePath(name)))
        return {};

    // Qt 6.11.1 uses target + ".download" until it replaces the target.
    // Check both names before accepting. The default name may have been
    // suggested before another page (even in a different profile) started.
    const auto key = [](QString path) {
#if defined(Q_OS_WIN) || defined(Q_OS_MACOS)
        return path.normalized(QString::NormalizationForm_C).toCaseFolded();
#else
        return path;
#endif
    };
    const auto parent = [](const QDir &dir) {
        const auto canonical = dir.canonicalPath();
        return canonical.isEmpty() ? dir.absolutePath() : canonical;
    };
    const QDir target(parent(folder));
    const QString partial = QStringLiteral(".download");
    QSet<QString> busy;
    for (const auto &path : activePaths) {
        const QFileInfo info(QDir::fromNativeSeparators(path));
        const auto other = key(QDir(parent(info.dir())).filePath(info.fileName()));
        busy.insert(other);
        busy.insert(other + partial);
    }

    const auto dot = name.lastIndexOf('.');
    const auto stem = dot > 0 ? name.left(dot) : name;
    const auto extension = dot > 0 ? name.mid(dot) : QString();
    for (int number = 0; number < 256; ++number) {
        const auto leaf = number ? stem + " (" + QString::number(number) + ')' + extension : name;
        const auto path = target.filePath(leaf);
        const auto candidate = key(path);
        const QFileInfo file(path), temporary(path + partial);
        if (!busy.contains(candidate) && !busy.contains(candidate + partial)
            && !file.isSymLink() && (!file.exists() || (explicitPath && file.isFile()))
            && !temporary.isSymLink() && !temporary.exists())
            return leaf;
        if (explicitPath) break; // never redirect a confirmed Save As
    }
    return {};
}

bool FeriaBrowserPolicy::canOpenDownload(const QString &file) const
{
    // A remote Content-Type or display name must never grant execution.
    const QString path = QDir::fromNativeSeparators(file);
    if (!localFileName(path)) return false;
    static const QSet<QString> types{
        "txt", "pdf", "epub", "cbz", "cbr", "fb2", "mobi",
        "png", "jpg", "jpeg", "webp", "avif", "gif", "bmp", "tif", "tiff", "heic",
        "mp3", "m4a", "m4b", "aac", "ogg", "opus", "oga", "flac", "wav", "wma", "aiff",
        "mp4", "m4v", "mov", "webm", "mkv", "avi", "mpg", "mpeg", "ogv", "wmv"
    };
    return types.contains(QFileInfo(path).suffix().toLower());
}

bool FeriaBrowserPolicy::openDownload(const QString &file, bool folder) const
{
    const QString path = QDir::fromNativeSeparators(file);
    if (!localFileName(path)) return false;
    const QFileInfo receipt(path);
    if (folder) {
        const QFileInfo directory(receipt.absolutePath());
        if (!directory.isDir()) return false;
        return QDesktopServices::openUrl(QUrl::fromLocalFile(directory.absoluteFilePath()));
    }
    if (!canOpenDownload(path) || !receipt.isFile() || receipt.isSymLink()
        || !canOpenDownload(receipt.canonicalFilePath())) return false;
#ifndef Q_OS_WIN
    if (receipt.isExecutable()) return false;
#endif
    return QDesktopServices::openUrl(QUrl::fromLocalFile(path));
}

QVariantMap FeriaBrowserPolicy::chooseDownloadTarget(QObject *view, const QString &directory,
                                                    const QString &name, const QUrl &source,
                                                    const QString &mediaType)
{
    // WebEngine deletes an unaccepted request when downloadRequested returns.
    // No saved QObject, nested Qt event loop or staging file is needed.
    const QVariantMap unavailable{{"error", tr("Couldn’t choose a download location.")}};
#ifdef Q_OS_WIN
    QPointer<QQuickItem> item(qobject_cast<QQuickItem *>(view));
    if (m_choosingDownload || QGuiApplication::platformName() != "windows"
        || !item || !m_runtime->hasView(item) || !item->window()
        || !item->isVisible() || !item->window()->isVisible())
        return unavailable;
    QScopedValueRollback<bool> busy(m_choosingDownload, true);
    const HWND owner = reinterpret_cast<HWND>(item->window()->winId());
    if (!owner || FAILED(CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED))) return unavailable;
    const auto uninitialize = qScopeGuard([] { CoUninitialize(); });
    IFileSaveDialog *dialog = nullptr;
    if (FAILED(CoCreateInstance(CLSID_FileSaveDialog, nullptr, CLSCTX_INPROC_SERVER,
                                IID_PPV_ARGS(&dialog)))) return unavailable;
    const auto releaseDialog = qScopeGuard([dialog] { dialog->Release(); });
    FILEOPENDIALOGOPTIONS options{};
    if (FAILED(dialog->GetOptions(&options)) ||
        FAILED(dialog->SetOptions(options | FOS_FORCEFILESYSTEM | FOS_DONTADDTORECENT
            | FOS_PATHMUSTEXIST | FOS_NOCHANGEDIR | FOS_OVERWRITEPROMPT | FOS_NODEREFERENCELINKS)))
        return unavailable;
    const auto safety = downloadReview(name, mediaType, source);
    if (safety.value("blocked").toBool()) return unavailable;
    const bool review = safety.value("review").toBool();
    const QString host = QString::fromLatin1(QUrl::toAce(source.host())).left(256);
    const auto title = (review ? tr("Review download")
        : host.isEmpty() ? tr("Save download") : tr("Save download from %1").arg(host)).toStdWString();
    if (FAILED(dialog->SetTitle(title.c_str()))) return unavailable;
    if (review) {
        IFileDialogCustomize *controls = nullptr;
        if (FAILED(dialog->QueryInterface(IID_PPV_ARGS(&controls)))) return unavailable;
        const auto releaseControls = qScopeGuard([controls] { controls->Release(); });
        const auto origin = safety.value("source").toString();
        const auto note = tr("This file type can run software or change your device. Save only if you trust the source. "
                             "Feria has not scanned this file.\n%1\n%2")
                              .arg(origin.isEmpty() ? tr("Page-generated file") : origin, name).toStdWString();
        if (FAILED(controls->AddText(1, note.c_str()))
            || FAILED(dialog->SetOkButtonLabel(tr("Save anyway").toStdWString().c_str()))) return unavailable;
    }
    // Suggest Qt's name. Check for live transfers after the dialog returns.
    const QString leaf = QFileInfo(QDir::fromNativeSeparators(name)).fileName();
    if (!leaf.isEmpty() && !leaf.contains(':') && !leaf.contains(QChar::Null))
        dialog->SetFileName(leaf.toStdWString().c_str());
    const QString start = QDir::fromNativeSeparators(directory);
    IShellItem *folder = nullptr;
    if (localFileName(QDir(start).filePath("file")) && QFileInfo(start).isDir()
        && SUCCEEDED(SHCreateItemFromParsingName(QDir::toNativeSeparators(start).toStdWString().c_str(),
                                                 nullptr, IID_PPV_ARGS(&folder)))) {
        dialog->SetFolder(folder);
        folder->Release();
    }
    const auto result = dialog->Show(owner);
    if (result == HRESULT_FROM_WIN32(ERROR_CANCELLED)) return {};
    if (FAILED(result) || !item || !m_runtime->hasView(item)) return unavailable;
    IShellItem *selection = nullptr;
    if (FAILED(dialog->GetResult(&selection))) return unavailable;
    const auto releaseItem = qScopeGuard([selection] { selection->Release(); });
    PWSTR raw = nullptr;
    if (FAILED(selection->GetDisplayName(SIGDN_FILESYSPATH, &raw))) return unavailable;
    const auto path = QDir::fromNativeSeparators(QString::fromWCharArray(raw));
    CoTaskMemFree(raw);
    if (!localFileName(path)) return unavailable;
    const QFileInfo chosen(path);
    if (!review && needsDownloadReview(chosen.fileName(), {}))
        return {{"error", tr("Use a filename that does not turn this download into a program.")}};
    if (chosen.isDir() || chosen.isSymLink() || !chosen.absoluteDir().exists()) return unavailable;
    return {{"directory", chosen.absolutePath()}, {"name", chosen.fileName()}};
#else
    Q_UNUSED(view)
    Q_UNUSED(directory)
    Q_UNUSED(name)
    Q_UNUSED(source)
    Q_UNUSED(mediaType)
    return unavailable;
#endif
}
