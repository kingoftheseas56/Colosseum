#pragma once

#include "update/UpdateManifest.h"
#include "update/UpdateVersion.h"
#include "update/WindowsDelta.h"

#include <QObject>
#include <QString>
#include <QStringList>

#include <optional>

namespace Colosseum::Update {

struct InstallLaunch final {
    QString program;
    QStringList arguments;
    QString workingDirectory;
#ifdef Q_OS_WIN
    QString nativeArguments;
#endif
};

class UpdateInstallBridge final : public QObject {
    Q_OBJECT
public:
    // The path bundle is injectable so the safety rules can be tested against a
    // disposable layout without touching a user's real install or registry.
    struct Paths final {
        QString executablePath;
        QString expectedInstallRoot;
        QString registryInstallRoot;
        QString cacheRoot;
    };

    explicit UpdateInstallBridge(QObject* parent = nullptr);
    explicit UpdateInstallBridge(Paths paths, QObject* parent = nullptr);

    bool installedBuildEligible() const;
    bool windowsDeltaAvailable() const;
    bool canUseWindowsDelta(const WindowsDelta& delta) const;
    std::optional<InstallLaunch> prepareWindowsDelta(
        const QString& package, const WindowsDelta& delta, const QByteArray& descriptor,
        const QByteArray& descriptorSignature, const QByteArray& manifest,
        const QByteArray& manifestSignature, QString* error) const;
    void beginWindowsDeltaBoot(const QStringList& arguments);
    bool windowsDeltaBootBlocked() const;
    void notifyWindowsDeltaBoot(bool realFrame);
    std::optional<InstallLaunch> prepare(const QString& verifiedInstaller,
                                         const Version& target, QString* error) const;
    static bool verifyAndLaunchFull(const InstallLaunch& launch, const Manifest& manifest);
    static bool launchDetached(const InstallLaunch& launch, QString* error);
    void acknowledgeHealthyBoot(const QStringList& arguments);

private:
    static Paths defaultPaths();
    static QString cleanAbsolute(const QString& path);
    static bool samePath(const QString& left, const QString& right);
    static bool isWithin(const QString& root, const QString& child);
    static bool isSourceTreePath(const QString& path);
    static QString registryInstallRoot();

    QString exactSibling(const QString& name) const;
    bool removeExactSibling(const QString& candidate, const QString& expectedName) const;
    static void setError(QString* error, const QString& message);

    Paths m_paths;
    QString m_deltaHealthEvent;
    bool m_deltaFrame = false;
    bool m_deltaShell = false;
};

} // namespace Colosseum::Update
