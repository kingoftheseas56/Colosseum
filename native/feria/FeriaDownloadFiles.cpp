#include "FeriaBrowserPolicy.h"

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

#ifdef Q_OS_WIN
#include <QtCore/qt_windows.h>
#include <shlobj.h>
#include <shobjidl.h>
#endif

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
    const QString base = QFileInfo(path).fileName();
    return !base.isEmpty() && !base.endsWith('.') && !base.endsWith(' ');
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
                                                    const QString &name, const QUrl &source)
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
    const QString host = QString::fromLatin1(QUrl::toAce(source.host())).left(160);
    const auto title = (host.isEmpty() ? tr("Save download") : tr("Save download from %1").arg(host)).toStdWString();
    dialog->SetTitle(title.c_str());
    // Qt has already resolved a name collision in its default directory.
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
    if (chosen.isDir() || chosen.isSymLink() || !chosen.absoluteDir().exists()) return unavailable;
    return {{"directory", chosen.absolutePath()}, {"name", chosen.fileName()}};
#else
    Q_UNUSED(view)
    Q_UNUSED(directory)
    Q_UNUSED(name)
    Q_UNUSED(source)
    return unavailable;
#endif
}
