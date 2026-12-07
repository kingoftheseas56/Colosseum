#include <QCoreApplication>
#include <QDebug>
#include <QDir>
#include <QTimer>

#include <LPP_API_x64_CPP.h>

namespace {

class LivePPAgent final : public QObject {
public:
    LivePPAgent(const std::wstring &sdkPath, QObject *parent)
        : QObject(parent), m_agent(lpp::LppCreateDefaultAgent(nullptr, sdkPath.c_str()))
    {
        if (!lpp::LppIsValidDefaultAgent(&m_agent)) {
            qWarning("[dev] Live++ agent could not start. The ordinary rebuild is available.");
            return;
        }

        m_agent.EnableModule(lpp::LppGetCurrentModulePath(), lpp::LPP_MODULES_OPTION_NONE,
                             nullptr, nullptr);
        qInfo("[dev] Live++ requested registration for Colosseum");
    }

    ~LivePPAgent() override
    {
        if (lpp::LppIsValidDefaultAgent(&m_agent))
            lpp::LppDestroyDefaultAgent(&m_agent);
    }

private:
    lpp::LppDefaultAgent m_agent;
};

void startLivePP()
{
    const QString sdk = qEnvironmentVariable("COLOSSEUM_LIVEPP_RUNTIME");
    if (sdk.isEmpty())
        return;

    auto *app = QCoreApplication::instance();
    QTimer::singleShot(0, app, [app, sdk] {
        new LivePPAgent(QDir::toNativeSeparators(sdk).toStdWString(), app);
    });
}

Q_COREAPP_STARTUP_FUNCTION(startLivePP)

}
