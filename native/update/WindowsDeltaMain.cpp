#include "update/UpdateManifest.h"
#include "update/UpdateTrust.h"
#include "update/WindowsDelta.h"
#include "third_party/miniz/miniz.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QLockFile>
#include <QProcess>
#include <QSaveFile>
#include <QSet>
#include <QSettings>
#include <QUuid>

#include <windows.h>

using namespace Colosseum::Update;

namespace {

constexpr auto kApp = "native/build-msvc/colosseum.exe";
constexpr auto kRegistry = "HKEY_CURRENT_USER\\Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Colosseum";

const wchar_t* windowsPath(const QString& path)
{
    return reinterpret_cast<const wchar_t*>(path.utf16());
}

DWORD attributes(const QString& path)
{
    const auto native = QDir::toNativeSeparators(path);
    return GetFileAttributesW(windowsPath(native));
}

bool safePath(const QString& path)
{
    QFileInfo entry(path);
    for (;;) {
        const auto flags = attributes(entry.absoluteFilePath());
        if (flags == INVALID_FILE_ATTRIBUTES || (flags & FILE_ATTRIBUTE_REPARSE_POINT))
            return false;
        if (entry.absolutePath() == entry.absoluteFilePath())
            return true;
        entry.setFile(entry.absolutePath());
    }
}

bool present(const QString& path)
{
    return attributes(path) != INVALID_FILE_ATTRIBUTES;
}

bool writeFile(const QString& path, const QByteArray& bytes)
{
    QSaveFile output(path);
    return output.open(QIODevice::WriteOnly) && output.write(bytes) == bytes.size() && output.commit();
}

QByteArray digest(const QByteArray& bytes)
{
    return QCryptographicHash::hash(bytes, QCryptographicHash::Sha256);
}

bool matches(const QString& path, const WindowsManagedFile& entry)
{
    QFile input(path);
    return QFileInfo(path).isFile() && safePath(path) && input.open(QIODevice::ReadOnly)
        && input.size() == entry.size && sha256(&input, nullptr) == entry.sha256;
}

struct Tree {
    QStringList directories;
    QMap<QString, QString> files;
};

bool enumerate(const QString& root, const QString& relative, QSet<QString>& names, Tree& result)
{
    const auto directory = QDir(root).filePath(relative);
    if (!QFileInfo(directory).isDir() || !safePath(directory))
        return false;
    const auto entries = QDir(directory).entryInfoList(
        QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden | QDir::System);
    for (const auto& entry : entries) {
        const auto path = relative.isEmpty() ? entry.fileName() : relative + u'/' + entry.fileName();
        const auto key = path.toCaseFolded();
        if (!windowsInventoryPath(path) || names.contains(key) || !safePath(entry.absoluteFilePath()))
            return false;
        names.insert(key);
        if (entry.isDir()) {
            result.directories.append(path);
            if (!enumerate(root, path, names, result))
                return false;
        } else if (entry.isFile()) {
            result.files.insert(key, path);
        } else {
            return false;
        }
    }
    return true;
}

std::optional<Tree> tree(const QString& root)
{
    Tree result;
    QSet<QString> names;
    if (!enumerate(root, {}, names, result))
        return std::nullopt;
    return result;
}

bool removeTree(const QString& path)
{
    return !present(path) || (tree(path).has_value() && QDir(path).removeRecursively());
}

bool moveTree(const QString& from, const QString& to)
{
    const auto source = QDir::toNativeSeparators(from);
    const auto destination = QDir::toNativeSeparators(to);
    return safePath(from) && safePath(QFileInfo(to).absolutePath()) && !present(to)
        && MoveFileExW(windowsPath(source), windowsPath(destination), MOVEFILE_WRITE_THROUGH);
}

bool copyFile(const QString& from, const QString& to)
{
    if (!safePath(from) || !QDir().mkpath(QFileInfo(to).absolutePath())
        || !safePath(QFileInfo(to).absolutePath()))
        return false;
    const auto source = QDir::toNativeSeparators(from);
    const auto destination = QDir::toNativeSeparators(to);
    return CopyFileW(windowsPath(source), windowsPath(destination), TRUE);
}

bool preserveUnmanaged(const QString& live, const QString& stage, const Tree& installed,
                       const WindowsInventory& base)
{
    for (auto it = installed.files.cbegin(); it != installed.files.cend(); ++it) {
        if (it.key() == QLatin1String(kWindowsInventory) || base.files.contains(it.key()))
            continue;
        if (!copyFile(QDir(live).filePath(it.value()), QDir(stage).filePath(it.value())))
            return false;
    }
    // Keep unmanaged empty directories too. Directories that held old managed
    // files are reconstructed from the target and any preserved child files.
    QSet<QString> oldManagedDirectories;
    for (const auto& file : base.files) {
        for (qsizetype split = file.path.indexOf(u'/'); split >= 0; split = file.path.indexOf(u'/', split + 1))
            oldManagedDirectories.insert(file.path.left(split).toCaseFolded());
    }
    for (const auto& directory : installed.directories) {
        if (!oldManagedDirectories.contains(directory.toCaseFolded())
            && !QDir().mkpath(QDir(stage).filePath(directory)))
            return false;
    }
    return true;
}

class Archive {
public:
    explicit Archive(QFile& file)
    {
        m_zip.m_pIO_opaque = &file;
        m_zip.m_pRead = [](void* opaque, mz_uint64 offset, void* buffer, size_t size) -> size_t {
            auto* input = static_cast<QFile*>(opaque);
            if (offset > static_cast<mz_uint64>(input->size()) || !input->seek(static_cast<qint64>(offset)))
                return 0;
            return static_cast<size_t>(qMax<qint64>(0, input->read(static_cast<char*>(buffer), size)));
        };
        m_open = mz_zip_reader_init(&m_zip, file.size(), 0);
    }

    ~Archive() { if (m_open) mz_zip_reader_end(&m_zip); }

    bool index()
    {
        if (!m_open || mz_zip_reader_get_num_files(&m_zip) > 40001)
            return false;
        for (mz_uint i = 0; i < mz_zip_reader_get_num_files(&m_zip); ++i) {
            mz_zip_archive_file_stat info{};
            if (!mz_zip_reader_file_stat(&m_zip, i, &info) || info.m_is_directory
                || info.m_is_encrypted || !info.m_is_supported)
                return false;
            const mz_uint length = mz_zip_reader_get_filename(&m_zip, i, nullptr, 0);
            if (length <= 1 || length > 4097)
                return false;
            QByteArray utf8(length, '\0');
            if (mz_zip_reader_get_filename(&m_zip, i, utf8.data(), length) != length)
                return false;
            utf8.chop(1);
            const auto name = QString::fromUtf8(utf8);
            const auto key = name.toCaseFolded();
            if (name.toUtf8() != utf8 || !windowsInventoryPath(name) || m_entries.contains(key))
                return false;
            m_entries.insert(key, Entry{i, name, info.m_uncomp_size});
        }
        return true;
    }

    QByteArray inventory()
    {
        const auto entry = m_entries.take(QString::fromLatin1(kWindowsInventory));
        if (entry.path != QLatin1String(kWindowsInventory) || entry.size > kWindowsInventoryLimit)
            return {};
        QByteArray data(static_cast<qsizetype>(entry.size), '\0');
        return mz_zip_reader_extract_to_mem(&m_zip, entry.index, data.data(), data.size(), 0)
            ? data : QByteArray{};
    }

    bool extract(const QString& key, const WindowsManagedFile& file, const QString& destination)
    {
        const auto entry = m_entries.take(key);
        if (entry.path != file.path || entry.size != static_cast<mz_uint64>(file.size)
            || !QDir().mkpath(QFileInfo(destination).absolutePath())
            || !safePath(QFileInfo(destination).absolutePath()) || present(destination))
            return false;
        QFile output(destination);
        if (!output.open(QIODevice::WriteOnly | QIODevice::NewOnly))
            return false;
        const auto write = [](void* opaque, mz_uint64 offset, const void* data, size_t count) -> size_t {
            auto* file = static_cast<QFile*>(opaque);
            if (offset != static_cast<mz_uint64>(file->pos()))
                return 0;
            return static_cast<size_t>(qMax<qint64>(0, file->write(static_cast<const char*>(data), count)));
        };
        return mz_zip_reader_extract_to_callback(&m_zip, entry.index, write, &output, 0) && output.flush();
    }

    bool empty() const { return m_entries.isEmpty(); }

private:
    struct Entry { mz_uint index = 0; QString path; mz_uint64 size = 0; };
    mz_zip_archive m_zip{};
    QMap<QString, Entry> m_entries;
    bool m_open = false;
};

class Install {
public:
    explicit Install(const QString& owner)
        : m_parent(QFileInfo(owner).absolutePath()),
          m_live(QDir(m_parent).filePath(QStringLiteral("Colosseum"))),
          m_stage(QDir(m_parent).filePath(QStringLiteral("Colosseum.__delta-new"))),
          m_backup(QDir(m_parent).filePath(QStringLiteral("Colosseum.__delta-old"))),
          m_failed(QDir(m_parent).filePath(QStringLiteral("Colosseum.__delta-failed"))),
          m_journal(QDir(owner).filePath(QStringLiteral("delta-journal"))),
          m_fallback(QDir(owner).filePath(QStringLiteral("delta-fallback")))
    {}

    bool recover()
    {
        if (!present(m_journal))
            return !present(m_stage) && !present(m_backup) && !present(m_failed);
        if (!safePath(m_journal))
            return false;
        const auto lines = readWindowsUpdateFile(m_journal, 256).split('\n');
        if (lines.size() != 3 || !lines.last().isEmpty())
            return false;
        const auto phase = lines.at(0);
        const auto version = Version::parseCanonical(QString::fromLatin1(lines.at(1)));
        if (!version || (phase != "preparing" && phase != "trial" && phase != "healthy"))
            return false;
        if (phase == "healthy")
            return present(m_live) && removeTree(m_backup) && removeTree(m_stage)
                && removeTree(m_failed) && QFile::remove(m_journal);
        if (phase == "preparing" && (present(m_backup) || present(m_failed)))
            return false;
        if (present(m_backup)) {
            if (present(m_live) && !moveTree(m_live, m_failed))
                return false;
            if (!moveTree(m_backup, m_live))
                return false;
        }
        if (phase == "trial" && !writeFile(m_fallback, version->canonical().toLatin1()))
            return false;
        return present(m_live) && removeTree(m_stage) && removeTree(m_failed) && QFile::remove(m_journal);
    }

    bool launch(const QStringList& args = {})
    {
        QProcess process;
        process.setProgram(QDir(m_live).filePath(QString::fromLatin1(kApp)));
        process.setWorkingDirectory(m_live);
        process.setArguments(args);
        return safePath(process.program()) && process.startDetached();
    }

    int preserveFull()
    {
        const auto fullStage = QDir(m_parent).filePath(QStringLiteral("Colosseum.__update-new"));
        const auto installed = tree(m_live);
        const auto staged = tree(fullStage);
        const auto inventoryPath = QString::fromLatin1(kWindowsInventory);
        const auto base = parseWindowsInventory(readWindowsUpdateFile(
            QDir(m_live).filePath(inventoryPath), kWindowsInventoryLimit));
        const auto target = parseWindowsInventory(readWindowsUpdateFile(
            QDir(fullStage).filePath(inventoryPath), kWindowsInventoryLimit));
        if (!installed || !staged || !target)
            return 1;
        for (auto it = target->files.cbegin(); it != target->files.cend(); ++it) {
            if (staged->files.value(it.key()) != it->path || !matches(QDir(fullStage).filePath(it->path), *it))
                return 1;
        }
        // The full payload is complete, but there is no reliable ownership
        // map for the previous tree. Keep that entire tree after the repair.
        if (!base)
            return 3;
        return preserveUnmanaged(m_live, fullStage, *installed, *base) ? 0 : 1;
    }

    int apply(const QStringList& args)
    {
        bool pidOk = false;
        const auto parentPid = args.at(7).toUInt(&pidOk);
        if (!pidOk || !parentPid || !waitParent(parentPid))
            return reject("parent", false);

        const auto deltaBytes = readWindowsUpdateFile(args.at(3), kWindowsDescriptorLimit);
        const auto signature = readWindowsUpdateFile(args.at(4), 64);
        const auto manifestBytes = readWindowsUpdateFile(args.at(5), 512 * 1024);
        const auto manifestSignature = readWindowsUpdateFile(args.at(6), 64);
        const auto key = embeddedUpdatePublicKey();
        if (!verifyEd25519Raw(manifestBytes, manifestSignature, key, nullptr))
            return reject("signature", true);
        const auto manifest = parseManifest(manifestBytes, nullptr);
        if (!manifest || manifest->schemaVersion != 1)
            return reject("manifest", true);
        const auto target = manifest->version.canonical().toLatin1();
        if (!verifyEd25519Raw(deltaBytes, signature, key, nullptr))
            return fallback(target, "signature");
        const auto delta = parseWindowsDelta(deltaBytes);
        if (!delta || delta->targetVersion.compare(manifest->version) != 0
            || delta->releaseManifestSha256 != digest(manifestBytes)
            || delta->assetSize >= manifest->installerSize)
            return fallback(target, "descriptor");

        if (!journal("preparing", target))
            return fallback(target, "journal");
        const auto installed = tree(m_live);
        const auto baseBytes = readWindowsUpdateFile(QDir(m_live).filePath(QString::fromLatin1(kWindowsInventory)),
                                                    kWindowsInventoryLimit);
        const auto base = parseWindowsInventory(baseBytes);
        if (!installed || !base || digest(baseBytes) != delta->baseInventorySha256
            || base->version.compare(delta->baseVersion) != 0)
            return fallback(target, "base");
        for (auto it = base->files.cbegin(); it != base->files.cend(); ++it) {
            if (installed->files.value(it.key()) != it->path || !matches(QDir(m_live).filePath(it->path), *it))
                return fallback(target, "base_files");
        }
        QFile archiveFile(args.at(2));
        if (!safePath(archiveFile.fileName()) || !archiveFile.open(QIODevice::ReadOnly)
            || archiveFile.size() != delta->assetSize || sha256(&archiveFile, nullptr) != delta->assetSha256)
            return fallback(target, "payload");
        Archive archive(archiveFile);
        if (!archive.index())
            return fallback(target, "archive");
        const auto nextBytes = archive.inventory();
        const auto next = parseWindowsInventory(nextBytes);
        if (!next || next->version.compare(delta->targetVersion) != 0
            || digest(nextBytes) != delta->targetInventorySha256)
            return fallback(target, "inventory");

        if (!QDir().mkdir(m_stage))
            return fallback(target, "stage");
        for (auto it = next->files.cbegin(); it != next->files.cend(); ++it) {
            const auto destination = QDir(m_stage).filePath(it->path);
            const auto old = base->files.constFind(it.key());
            const bool reused = old != base->files.cend() && *old == *it;
            const bool copied = reused ? copyFile(QDir(m_live).filePath(old->path), destination)
                                       : archive.extract(it.key(), *it, destination);
            if (!copied || !matches(destination, *it))
                return fallback(target, "target_files");
        }
        if (!archive.empty() || !preserveUnmanaged(m_live, m_stage, *installed, *base)
            || !writeFile(QDir(m_stage).filePath(QString::fromLatin1(kWindowsInventory)), nextBytes))
            return fallback(target, "stage_contents");
        if (present(m_fallback) && !QFile::remove(m_fallback))
            return fallback(target, "fallback_state");
        if (!journal("trial", target) || !moveTree(m_live, m_backup) || !moveTree(m_stage, m_live))
            return fallback(target, "swap");
        if (!healthyBoot())
            return fallback(target, "boot");
        if (!journal("healthy", target))
            return reject("health_journal", false);

        // Existing shortcuts and registry paths stay stable. Only update a
        // per-user record that refers to this exact installed product.
        QSettings registry(QString::fromLatin1(kRegistry), QSettings::NativeFormat);
        if (QDir::cleanPath(registry.value(QStringLiteral("InstallLocation")).toString())
                .compare(m_live, Qt::CaseInsensitive) == 0)
            registry.setValue(QStringLiteral("DisplayVersion"), QString::fromLatin1(target));
        qInfo("DELTA COMMITTED");
        if (!recover())
            qWarning("DELTA WARN backup_cleanup_pending");
        return 0;
    }

private:
    bool waitParent(DWORD pid)
    {
        HANDLE parent = OpenProcess(SYNCHRONIZE, FALSE, pid);
        if (!parent)
            return GetLastError() == ERROR_INVALID_PARAMETER;
        const auto wait = WaitForSingleObject(parent, 10 * 60 * 1000);
        CloseHandle(parent);
        return wait == WAIT_OBJECT_0;
    }

    bool journal(const QByteArray& phase, const QByteArray& target)
    {
        return writeFile(m_journal, phase + '\n' + target + '\n');
    }

    bool healthyBoot()
    {
        auto id = QUuid::createUuid().toString(QUuid::Id128);
        const auto name = QStringLiteral("Local\\ColosseumDeltaHealth-") + id;
        HANDLE ready = CreateEventW(nullptr, TRUE, FALSE, windowsPath(name));
        if (!ready || GetLastError() == ERROR_ALREADY_EXISTS) {
            if (ready)
                CloseHandle(ready);
            return false;
        }
        QProcess process;
        process.setProgram(QDir(m_live).filePath(QString::fromLatin1(kApp)));
        process.setWorkingDirectory(m_live);
        process.setArguments({QStringLiteral("--windows-update-health=") + name});
        qint64 pid = 0;
        if (!safePath(process.program()) || !process.startDetached(&pid)) {
            CloseHandle(ready);
            return false;
        }
        HANDLE child = OpenProcess(SYNCHRONIZE | PROCESS_TERMINATE, FALSE, static_cast<DWORD>(pid));
        bool ok = WaitForSingleObject(ready, 0) == WAIT_OBJECT_0;
        if (child && !ok) {
            const HANDLE handles[] = {ready, child};
            ok = WaitForMultipleObjects(2, handles, FALSE, 120000) == WAIT_OBJECT_0;
            if (!ok && WaitForSingleObject(child, 0) == WAIT_TIMEOUT) {
                TerminateProcess(child, 1);
                WaitForSingleObject(child, 15000);
            }
        }
        if (child)
            CloseHandle(child);
        CloseHandle(ready);
        return ok;
    }

    int fallback(const QByteArray& target, const char* reason)
    {
        const bool saved = writeFile(m_fallback, target);
        const bool recovered = recover();
        if (recovered)
            launch();
        qWarning("DELTA FALLBACK %s state=%d recovered=%d", reason, saved, recovered);
        return 2;
    }

    int reject(const char* reason, bool relaunch)
    {
        if (relaunch)
            launch();
        qWarning("DELTA REJECTED %s", reason);
        return 1;
    }

    QString m_parent;
    QString m_live;
    QString m_stage;
    QString m_backup;
    QString m_failed;
    QString m_journal;
    QString m_fallback;
};

} // namespace

int main(int argc, char** argv)
{
    QCoreApplication app(argc, argv);
    const auto owner = QCoreApplication::applicationDirPath();
    if (QFileInfo(owner).fileName().compare(QLatin1String(kWindowsUpdaterDirectory), Qt::CaseInsensitive)
            || !safePath(owner))
        return 1;
    QLockFile lock(QDir(owner).filePath(QStringLiteral("delta-lock")));
    if (!lock.tryLock())
        return 1;
    Install install(owner);
    if (!install.recover())
        return 1;
    const auto args = app.arguments();
    if (args.size() == 1)
        return install.launch() ? 0 : 1;
    if (args.size() == 2 && args.at(1) == QLatin1String("--preserve-full"))
        return install.preserveFull();
    if (args.size() == 8 && args.at(1) == QLatin1String("--apply"))
        return install.apply(args);
    return 1;
}
