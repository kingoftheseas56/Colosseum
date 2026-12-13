#include "update/UpdateInstallBridge.h"

#include "update/UpdateCache.h"
#include "update/UpdateTrust.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QProcess>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSettings>
#include <QStandardPaths>
#include <QUuid>
#ifdef Q_OS_WIN
#include <windows.h>
#endif

namespace Colosseum::Update {
namespace {

constexpr auto kInstallRegistryKey =
    "HKEY_CURRENT_USER\\Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Colosseum";

#ifdef Q_OS_WIN
bool safeExistingPath(const QString& path)
{
    QFileInfo entry(path);
    for (;;) {
        const QString native = QDir::toNativeSeparators(entry.absoluteFilePath());
        const DWORD flags = GetFileAttributesW(reinterpret_cast<const wchar_t*>(native.utf16()));
        if (flags == INVALID_FILE_ATTRIBUTES || (flags & FILE_ATTRIBUTE_REPARSE_POINT))
            return false;
        if (entry.absolutePath() == entry.absoluteFilePath())
            return true;
        entry.setFile(entry.absolutePath());
    }
}

bool writeSmallFile(const QString& path, const QByteArray& data)
{
    if (QFileInfo::exists(path) && !safeExistingPath(path))
        return false;
    QSaveFile file(path);
    return file.open(QIODevice::WriteOnly) && file.write(data) == data.size() && file.commit();
}
#endif

QString localAppDataRoot()
{
    // NSIS installs beneath the user's Local AppData directory, not beneath
    // the application-specific Brotherhood/Colosseum data directory.
    QString root = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation);
    if (root.isEmpty())
        root = qEnvironmentVariable("LOCALAPPDATA");
    return root;
}

} // namespace

UpdateInstallBridge::UpdateInstallBridge(QObject* parent)
    : QObject(parent), m_paths(defaultPaths())
{
}

UpdateInstallBridge::UpdateInstallBridge(Paths paths, QObject* parent)
    : QObject(parent), m_paths(std::move(paths))
{
    const Paths defaults = defaultPaths();
    if (m_paths.executablePath.isEmpty())
        m_paths.executablePath = defaults.executablePath;
    if (m_paths.expectedInstallRoot.isEmpty())
        m_paths.expectedInstallRoot = defaults.expectedInstallRoot;
    if (m_paths.registryInstallRoot.isEmpty())
        m_paths.registryInstallRoot = defaults.registryInstallRoot;
    if (m_paths.cacheRoot.isEmpty())
        m_paths.cacheRoot = defaults.cacheRoot;
}

UpdateInstallBridge::Paths UpdateInstallBridge::defaultPaths()
{
    Paths paths;
    paths.executablePath = QCoreApplication::applicationFilePath();
    if (paths.executablePath.isEmpty())
        paths.executablePath = QStringLiteral("colosseum.exe");
    paths.expectedInstallRoot = QDir(localAppDataRoot()).filePath(
        QStringLiteral("Programs/Colosseum"));
    paths.registryInstallRoot = registryInstallRoot();
    paths.cacheRoot = UpdateCache::productionRoot();
    return paths;
}

QString UpdateInstallBridge::cleanAbsolute(const QString& path)
{
    if (path.isEmpty())
        return {};
    return QDir::cleanPath(QFileInfo(path).absoluteFilePath());
}

bool UpdateInstallBridge::samePath(const QString& left, const QString& right)
{
    const QString a = cleanAbsolute(left);
    const QString b = cleanAbsolute(right);
    if (a.isEmpty() || b.isEmpty())
        return false;
#ifdef Q_OS_WIN
    return a.compare(b, Qt::CaseInsensitive) == 0;
#else
    return a == b;
#endif
}

bool UpdateInstallBridge::isWithin(const QString& root, const QString& child)
{
    const QString cleanRoot = cleanAbsolute(root);
    const QString cleanChild = cleanAbsolute(child);
    if (cleanRoot.isEmpty() || cleanChild.isEmpty())
        return false;
    if (samePath(cleanRoot, cleanChild))
        return true;
    QString prefix = cleanRoot;
    if (!prefix.endsWith(QLatin1Char('/')))
        prefix += QLatin1Char('/');
#ifdef Q_OS_WIN
    return cleanChild.startsWith(prefix, Qt::CaseInsensitive);
#else
    return cleanChild.startsWith(prefix);
#endif
}

bool UpdateInstallBridge::isSourceTreePath(const QString& path)
{
    QFileInfo current(cleanAbsolute(path));
    QDir directory = current.isDir() ? current.absoluteDir() : current.absoluteDir();
    while (directory.exists()) {
        const QFileInfo gitMarker(directory.filePath(QStringLiteral(".git")));
        if (gitMarker.exists())
            return true;
        const QString parent = directory.absolutePath();
        if (!directory.cdUp() || directory.absolutePath() == parent)
            break;
    }
    return false;
}

QString UpdateInstallBridge::registryInstallRoot()
{
    QSettings settings(QString::fromLatin1(kInstallRegistryKey), QSettings::NativeFormat);
    return settings.value(QStringLiteral("InstallLocation")).toString();
}

bool UpdateInstallBridge::installedBuildEligible() const
{
#ifndef Q_OS_WIN
    // The v1 updater contract is a Windows installer contract. Non-Windows
    // builds fail closed until a platform-aware install bridge exists.
    return false;
#else
    if (qEnvironmentVariableIsSet("COLOSSEUM_DEV"))
        return false;

    const QString executable = cleanAbsolute(m_paths.executablePath);
    const QString installRoot = cleanAbsolute(m_paths.expectedInstallRoot);
    const QString expectedExecutable = QDir(installRoot).filePath(
        QStringLiteral("native/build-msvc/colosseum.exe"));
    if (executable.isEmpty() || installRoot.isEmpty()
        || !QFileInfo(executable).isFile()
        || !QDir(installRoot).exists()
        || !samePath(executable, expectedExecutable)
        || isSourceTreePath(executable))
        return false;

    QString registeredRoot = m_paths.registryInstallRoot;
    if (registeredRoot.isEmpty())
        registeredRoot = registryInstallRoot();
    return !registeredRoot.isEmpty() && samePath(registeredRoot, installRoot);
#endif
}

bool UpdateInstallBridge::windowsDeltaAvailable() const
{
#ifndef Q_OS_WIN
    return false;
#else
    const auto helper = QDir(exactSibling(QString::fromLatin1(kWindowsUpdaterDirectory)))
                            .filePath(QString::fromLatin1(kWindowsUpdaterExe));
    const auto inventory = QDir(m_paths.expectedInstallRoot).filePath(QString::fromLatin1(kWindowsInventory));
    return installedBuildEligible() && QFileInfo(helper).isFile() && safeExistingPath(helper)
        && QFileInfo(inventory).isFile() && safeExistingPath(inventory);
#endif
}

bool UpdateInstallBridge::canUseWindowsDelta(const WindowsDelta& delta) const
{
    if (!windowsDeltaAvailable())
        return false;
    const auto predecessor = QDir(m_paths.expectedInstallRoot).filePath(QString::fromLatin1(kWindowsInventory));
    const auto bytes = readWindowsUpdateFile(predecessor, kWindowsInventoryLimit);
    if (QCryptographicHash::hash(bytes, QCryptographicHash::Sha256) != delta.baseInventorySha256)
        return false;
    const auto fallback = QDir(exactSibling(QString::fromLatin1(kWindowsUpdaterDirectory)))
                              .filePath(QStringLiteral("delta-fallback"));
    return readWindowsUpdateFile(fallback, 64) != delta.targetVersion.canonical().toLatin1();
}

std::optional<InstallLaunch> UpdateInstallBridge::prepareWindowsDelta(
    const QString& package, const WindowsDelta& delta, const QByteArray& descriptor,
    const QByteArray& descriptorSignature, const QByteArray& manifest,
    const QByteArray& manifestSignature, QString* error) const
{
#ifndef Q_OS_WIN
    Q_UNUSED(package);
    Q_UNUSED(delta);
    Q_UNUSED(descriptor);
    Q_UNUSED(descriptorSignature);
    Q_UNUSED(manifest);
    Q_UNUSED(manifestSignature);
    setError(error, QStringLiteral("windows_delta_unsupported"));
    return std::nullopt;
#else
    const UpdateCache cache(m_paths.cacheRoot);
    const auto expected = cache.installerPath(delta.targetVersion, delta.assetName);
    if (!canUseWindowsDelta(delta) || !samePath(expected, package) || !safeExistingPath(package)
        || QFileInfo(package).size() != delta.assetSize) {
        setError(error, QStringLiteral("windows_delta_ineligible"));
        return std::nullopt;
    }
    const QDir directory(QFileInfo(package).absolutePath());
    const auto descriptorName = directory.filePath(QString::fromLatin1(kWindowsDeltaDescriptor));
    const auto manifestName = directory.filePath(QStringLiteral("colosseum-update-v1.json"));
    const auto signatureName = descriptorName + QStringLiteral(".sig");
    const auto manifestSigName = manifestName + QStringLiteral(".sig");
    if (!writeSmallFile(descriptorName, descriptor) || !writeSmallFile(signatureName, descriptorSignature)
        || !writeSmallFile(manifestName, manifest) || !writeSmallFile(manifestSigName, manifestSignature)) {
        setError(error, QStringLiteral("windows_delta_metadata_write"));
        return std::nullopt;
    }

    InstallLaunch launch;
    launch.workingDirectory = exactSibling(QString::fromLatin1(kWindowsUpdaterDirectory));
    launch.program = QDir(launch.workingDirectory).filePath(QString::fromLatin1(kWindowsUpdaterExe));
    launch.arguments = {QStringLiteral("--apply"), QFileInfo(package).absoluteFilePath(), descriptorName,
                        signatureName, manifestName, manifestSigName,
                        QString::number(QCoreApplication::applicationPid())};
    return launch;
#endif
}

void UpdateInstallBridge::beginWindowsDeltaBoot(const QStringList& arguments)
{
#ifdef Q_OS_WIN
    constexpr QLatin1String prefix("--windows-update-health=");
    static const QRegularExpression eventName(QStringLiteral("\\ALocal\\\\ColosseumDeltaHealth-[a-fA-F0-9]{32}\\z"));
    for (const QString& argument : arguments) {
        if (argument.startsWith(prefix) && eventName.match(argument.mid(prefix.size())).hasMatch()
            && installedBuildEligible()) {
            m_deltaHealthEvent = argument.mid(prefix.size());
            break;
        }
    }
#else
    Q_UNUSED(arguments);
#endif
}

bool UpdateInstallBridge::windowsDeltaBootBlocked() const
{
#ifndef Q_OS_WIN
    return false;
#else
    if (!m_deltaHealthEvent.isEmpty() || !installedBuildEligible())
        return false;
    const QDir updater(exactSibling(QString::fromLatin1(kWindowsUpdaterDirectory)));
    return QFileInfo::exists(updater.filePath(QStringLiteral("delta-journal")));
#endif
}

void UpdateInstallBridge::notifyWindowsDeltaBoot(bool realFrame)
{
#ifdef Q_OS_WIN
    if (m_deltaHealthEvent.isEmpty())
        return;
    if (realFrame)
        m_deltaFrame = true;
    else
        m_deltaShell = true;
    if (!m_deltaFrame || !m_deltaShell)
        return;
    HANDLE event = OpenEventW(EVENT_MODIFY_STATE, FALSE,
                              reinterpret_cast<const wchar_t*>(m_deltaHealthEvent.utf16()));
    if (event) {
        SetEvent(event);
        CloseHandle(event);
    }
    m_deltaHealthEvent.clear();
#else
    Q_UNUSED(realFrame);
#endif
}

void UpdateInstallBridge::setError(QString* error, const QString& message)
{
    if (error)
        *error = message;
}

std::optional<InstallLaunch> UpdateInstallBridge::prepare(const QString& verifiedInstaller,
                                                           const Version& target,
                                                           QString* error) const
{
#ifndef Q_OS_WIN
    Q_UNUSED(verifiedInstaller);
    Q_UNUSED(target);
    setError(error, QStringLiteral("automatic_install_unsupported_platform"));
    return std::nullopt;
#else
    if (!installedBuildEligible()) {
        setError(error, QStringLiteral("installed_build_required"));
        return std::nullopt;
    }

    const QString cacheRoot = cleanAbsolute(m_paths.cacheRoot);
    const QString installer = cleanAbsolute(verifiedInstaller);
    const QString versionRoot = QDir(cacheRoot).filePath(target.canonical());
    const QFileInfo info(installer);
    if (cacheRoot.isEmpty() || installer.isEmpty() || !info.isFile() || info.isSymLink()
        || !isWithin(versionRoot, installer)) {
        setError(error, QStringLiteral("verified_installer_outside_update_cache"));
        return std::nullopt;
    }

    InstallLaunch launch;
    launch.program = info.absoluteFilePath();
    launch.workingDirectory = info.absolutePath();
    launch.arguments = {
        QStringLiteral("/UPDATE=1"),
        QStringLiteral("/WAITPID=") + QString::number(QCoreApplication::applicationPid()),
        QStringLiteral("/TARGETVERSION=") + target.canonical(),
        QStringLiteral("/RESTART=1"),
    };
    const QString logPath = QDir(cacheRoot).filePath(
        QStringLiteral("update-%1.log").arg(target.canonical()));
    // NSIS GetOptions reads the raw command line. Keep /LOG= outside the
    // quotes and use backslashes so a path separator is not read as an option.
    launch.nativeArguments = QStringLiteral("/LOG=\"%1\"").arg(QDir::toNativeSeparators(logPath));
    return launch;
#endif
}

bool UpdateInstallBridge::verifyAndLaunchFull(const InstallLaunch& launch, const Manifest& manifest)
{
#ifndef Q_OS_WIN
    Q_UNUSED(launch);
    Q_UNUSED(manifest);
    return false;
#else
    // Hold a read lease through process creation. The cache is writable
    // between app sessions, and a persisted Ready state is not proof of bytes.
    if (QFileInfo(launch.program).fileName() != manifest.installerAsset || !safeExistingPath(launch.program))
        return false;
    const auto native = QDir::toNativeSeparators(launch.program);
    const HANDLE lease = CreateFileW(reinterpret_cast<const wchar_t*>(native.utf16()),
                                     GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING,
                                     FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
    if (lease == INVALID_HANDLE_VALUE)
        return false;
    FILE_ATTRIBUTE_TAG_INFO tag{};
    QFile payload(launch.program);
    const bool verified = GetFileInformationByHandleEx(lease, FileAttributeTagInfo, &tag, sizeof(tag))
        && !(tag.FileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) && payload.open(QIODevice::ReadOnly)
        && payload.size() == manifest.installerSize && sha256(&payload, nullptr) == manifest.installerSha256;
    payload.close();
    const bool launched = verified && launchDetached(launch, nullptr);
    CloseHandle(lease);
    return launched;
#endif
}

bool UpdateInstallBridge::launchDetached(const InstallLaunch& launch, QString* error)
{
#ifndef Q_OS_WIN
    Q_UNUSED(launch);
    setError(error, QStringLiteral("automatic_install_unsupported_platform"));
    return false;
#else
    if (launch.program.isEmpty() || launch.workingDirectory.isEmpty()) {
        setError(error, QStringLiteral("invalid_install_launch"));
        return false;
    }
    QProcess process;
    process.setProgram(launch.program);
    process.setArguments(launch.arguments);
    process.setWorkingDirectory(launch.workingDirectory);
    process.setNativeArguments(launch.nativeArguments);
    if (!process.startDetached()) {
        setError(error, QStringLiteral("installer_launch_failed"));
        return false;
    }
    return true;
#endif
}

QString UpdateInstallBridge::exactSibling(const QString& name) const
{
    const QString installRoot = cleanAbsolute(m_paths.expectedInstallRoot);
    const QFileInfo rootInfo(installRoot);
    return QDir(rootInfo.absoluteDir()).filePath(name);
}

bool UpdateInstallBridge::removeExactSibling(const QString& candidate,
                                             const QString& expectedName) const
{
    const QString expected = exactSibling(expectedName);
    const QFileInfo candidateInfo(cleanAbsolute(candidate));
    if (candidateInfo.isSymLink() || !candidateInfo.isDir()
        || !samePath(candidateInfo.absoluteFilePath(), expected))
        return false;
    return QDir(candidateInfo.absoluteFilePath()).removeRecursively();
}

void UpdateInstallBridge::acknowledgeHealthyBoot(const QStringList& arguments)
{
#ifndef Q_OS_WIN
    Q_UNUSED(arguments);
    return;
#else
    QString result;
    QString backup;
    QString target;
    for (const QString& argument : arguments) {
        if (argument.startsWith(QStringLiteral("--update-result=")))
            result = argument.mid(QStringLiteral("--update-result=").size());
        else if (argument.startsWith(QStringLiteral("--update-backup=")))
            backup = argument.mid(QStringLiteral("--update-backup=").size());
        else if (argument.startsWith(QStringLiteral("--update-target=")))
            target = argument.mid(QStringLiteral("--update-target=").size());
    }

    if (result == QLatin1String("success")) {
        if (arguments.contains(QStringLiteral("--update-retain-backup=1"))) {
            const auto expected = exactSibling(QStringLiteral("Colosseum.__update-old"));
            const auto saved = exactSibling(QStringLiteral("Colosseum.__full-recovery-")
                                            + QUuid::createUuid().toString(QUuid::Id128));
            if (!installedBuildEligible() || !samePath(backup, expected) || !QFileInfo(expected).isDir()
                || !safeExistingPath(expected) || !QDir().rename(expected, saved))
                qWarning("[update] could not move the previous install from %s", qUtf8Printable(expected));
            else
                qInfo("[update] previous install retained at %s", qUtf8Printable(saved));
        } else if (!backup.isEmpty() && !removeExactSibling(backup, QStringLiteral("Colosseum.__update-old"))) {
            qWarning("[update] refused unsafe backup cleanup: %s", qUtf8Printable(backup));
        }
    } else if (result == QLatin1String("rollback")) {
        if (!target.isEmpty() && !removeExactSibling(target, QStringLiteral("Colosseum.__update-new")))
            qWarning("[update] refused unsafe rollback cleanup: %s", qUtf8Printable(target));
    }
#endif
}

} // namespace Colosseum::Update
