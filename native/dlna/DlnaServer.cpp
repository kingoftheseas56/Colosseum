#include "DlnaServer.h"

#include "DlnaContentDirectory.h"
#include "DlnaMediaFiles.h"

#include <QDateTime>
#include <QFile>
#include <QSettings>
#include <QSysInfo>
#include <QUrl>
#include <QUuid>

#include "upnp.h"
#include "upnptools.h"
#include "UpnpActionRequest.h"
#include "UpnpExtraHeaders.h"
#include "UpnpFileInfo.h"
#include "UpnpStateVarRequest.h"
#include "UpnpSubscriptionRequest.h"
#include "ixml.h"

#include <chrono>
#include <string>

#ifndef COLOSSEUM_VERSION
#define COLOSSEUM_VERSION "0"
#endif

namespace {

const char* const kCdType = "urn:schemas-upnp-org:service:ContentDirectory:1";
const char* const kCdId = "urn:upnp-org:serviceId:ContentDirectory";
const char* const kCmType = "urn:schemas-upnp-org:service:ConnectionManager:1";
const char* const kCmId = "urn:upnp-org:serviceId:ConnectionManager";
// Microsoft's registrar: Xbox 360 and Windows Media Player-family clients look for it before
// they will browse; Kodi (via Platinum's MediaConnect) answers it with constants.
const char* const kRgType = "urn:microsoft.com:service:X_MS_MediaReceiverRegistrar:1";
const char* const kRgId = "urn:microsoft.com:serviceId:X_MS_MediaReceiverRegistrar";

// ContentDirectory:1 SCPD — exactly the actions implemented, with the standard evented
// state variables (ContainerUpdateIDs/TransferIDs included so the GENA contract is honest).
const char* const kCdScpd =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
    "<scpd xmlns=\"urn:schemas-upnp-org:service-1-0\">\n"
    "  <specVersion><major>1</major><minor>0</minor></specVersion>\n"
    "  <actionList>\n"
    "    <action><name>Browse</name>\n"
    "      <argumentList>\n"
    "        <argument><name>ObjectID</name><direction>in</direction><relatedStateVariable>A_ARG_TYPE_ObjectID</relatedStateVariable></argument>\n"
    "        <argument><name>BrowseFlag</name><direction>in</direction><relatedStateVariable>A_ARG_TYPE_BrowseFlag</relatedStateVariable></argument>\n"
    "        <argument><name>Filter</name><direction>in</direction><relatedStateVariable>A_ARG_TYPE_Filter</relatedStateVariable></argument>\n"
    "        <argument><name>StartingIndex</name><direction>in</direction><relatedStateVariable>A_ARG_TYPE_Index</relatedStateVariable></argument>\n"
    "        <argument><name>RequestedCount</name><direction>in</direction><relatedStateVariable>A_ARG_TYPE_Count</relatedStateVariable></argument>\n"
    "        <argument><name>SortCriteria</name><direction>in</direction><relatedStateVariable>A_ARG_TYPE_SortCriteria</relatedStateVariable></argument>\n"
    "        <argument><name>Result</name><direction>out</direction><relatedStateVariable>A_ARG_TYPE_Result</relatedStateVariable></argument>\n"
    "        <argument><name>NumberReturned</name><direction>out</direction><relatedStateVariable>A_ARG_TYPE_Count</relatedStateVariable></argument>\n"
    "        <argument><name>TotalMatches</name><direction>out</direction><relatedStateVariable>A_ARG_TYPE_Count</relatedStateVariable></argument>\n"
    "        <argument><name>UpdateID</name><direction>out</direction><relatedStateVariable>A_ARG_TYPE_UpdateID</relatedStateVariable></argument>\n"
    "      </argumentList>\n"
    "    </action>\n"
    "    <action><name>GetSystemUpdateID</name>\n"
    "      <argumentList>\n"
    "        <argument><name>Id</name><direction>out</direction><relatedStateVariable>SystemUpdateID</relatedStateVariable></argument>\n"
    "      </argumentList>\n"
    "    </action>\n"
    "    <action><name>GetSearchCapabilities</name>\n"
    "      <argumentList>\n"
    "        <argument><name>SearchCaps</name><direction>out</direction><relatedStateVariable>SearchCapabilities</relatedStateVariable></argument>\n"
    "      </argumentList>\n"
    "    </action>\n"
    "    <action><name>GetSortCapabilities</name>\n"
    "      <argumentList>\n"
    "        <argument><name>SortCaps</name><direction>out</direction><relatedStateVariable>SortCapabilities</relatedStateVariable></argument>\n"
    "      </argumentList>\n"
    "    </action>\n"
    "  </actionList>\n"
    "  <serviceStateTable>\n"
    "    <stateVariable sendEvents=\"yes\">\n"
    "      <name>SystemUpdateID</name><dataType>ui4</dataType>\n"
    "    </stateVariable>\n"
    "    <stateVariable sendEvents=\"yes\">\n"
    "      <name>ContainerUpdateIDs</name><dataType>string</dataType>\n"
    "    </stateVariable>\n"
    "    <stateVariable sendEvents=\"no\"><name>TransferIDs</name><dataType>string</dataType></stateVariable>\n"
    "    <stateVariable sendEvents=\"no\"><name>SearchCapabilities</name><dataType>string</dataType></stateVariable>\n"
    "    <stateVariable sendEvents=\"no\"><name>SortCapabilities</name><dataType>string</dataType></stateVariable>\n"
    "    <stateVariable sendEvents=\"no\"><name>A_ARG_TYPE_ObjectID</name><dataType>string</dataType></stateVariable>\n"
    "    <stateVariable sendEvents=\"no\"><name>A_ARG_TYPE_Result</name><dataType>string</dataType></stateVariable>\n"
    "    <stateVariable sendEvents=\"no\"><name>A_ARG_TYPE_BrowseFlag</name><dataType>string</dataType>\n"
    "      <allowedValues><allowedValue>BrowseMetadata</allowedValue><allowedValue>BrowseDirectChildren</allowedValue></allowedValues>\n"
    "    </stateVariable>\n"
    "    <stateVariable sendEvents=\"no\"><name>A_ARG_TYPE_Filter</name><dataType>string</dataType></stateVariable>\n"
    "    <stateVariable sendEvents=\"no\"><name>A_ARG_TYPE_SortCriteria</name><dataType>string</dataType></stateVariable>\n"
    "    <stateVariable sendEvents=\"no\"><name>A_ARG_TYPE_Index</name><dataType>ui4</dataType></stateVariable>\n"
    "    <stateVariable sendEvents=\"no\"><name>A_ARG_TYPE_Count</name><dataType>ui4</dataType></stateVariable>\n"
    "    <stateVariable sendEvents=\"no\"><name>A_ARG_TYPE_UpdateID</name><dataType>ui4</dataType></stateVariable>\n"
    "  </serviceStateTable>\n"
    "</scpd>\n";

// ConnectionManager:1 SCPD.
const char* const kCmScpd =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
    "<scpd xmlns=\"urn:schemas-upnp-org:service-1-0\">\n"
    "  <specVersion><major>1</major><minor>0</minor></specVersion>\n"
    "  <actionList>\n"
    "    <action><name>GetProtocolInfo</name>\n"
    "      <argumentList>\n"
    "        <argument><name>Source</name><direction>out</direction><relatedStateVariable>SourceProtocolInfo</relatedStateVariable></argument>\n"
    "        <argument><name>Sink</name><direction>out</direction><relatedStateVariable>SinkProtocolInfo</relatedStateVariable></argument>\n"
    "      </argumentList>\n"
    "    </action>\n"
    "    <action><name>GetCurrentConnectionIDs</name>\n"
    "      <argumentList>\n"
    "        <argument><name>ConnectionIDs</name><direction>out</direction><relatedStateVariable>CurrentConnectionIDs</relatedStateVariable></argument>\n"
    "      </argumentList>\n"
    "    </action>\n"
    "    <action><name>GetCurrentConnectionInfo</name>\n"
    "      <argumentList>\n"
    "        <argument><name>ConnectionID</name><direction>in</direction><relatedStateVariable>A_ARG_TYPE_ConnectionID</relatedStateVariable></argument>\n"
    "        <argument><name>RCSID</name><direction>out</direction><relatedStateVariable>A_ARG_TYPE_RcsID</relatedStateVariable></argument>\n"
    "        <argument><name>AVTransportID</name><direction>out</direction><relatedStateVariable>A_ARG_TYPE_AVTransportID</relatedStateVariable></argument>\n"
    "        <argument><name>ProtocolInfo</name><direction>out</direction><relatedStateVariable>A_ARG_TYPE_ProtocolInfo</relatedStateVariable></argument>\n"
    "        <argument><name>PeerConnectionManager</name><direction>out</direction><relatedStateVariable>A_ARG_TYPE_ConnectionManager</relatedStateVariable></argument>\n"
    "        <argument><name>PeerConnectionID</name><direction>out</direction><relatedStateVariable>A_ARG_TYPE_ConnectionID</relatedStateVariable></argument>\n"
    "        <argument><name>Direction</name><direction>out</direction><relatedStateVariable>A_ARG_TYPE_Direction</relatedStateVariable></argument>\n"
    "        <argument><name>Status</name><direction>out</direction><relatedStateVariable>A_ARG_TYPE_ConnectionStatus</relatedStateVariable></argument>\n"
    "      </argumentList>\n"
    "    </action>\n"
    "  </actionList>\n"
    "  <serviceStateTable>\n"
    "    <stateVariable sendEvents=\"yes\"><name>SourceProtocolInfo</name><dataType>string</dataType></stateVariable>\n"
    "    <stateVariable sendEvents=\"yes\"><name>SinkProtocolInfo</name><dataType>string</dataType></stateVariable>\n"
    "    <stateVariable sendEvents=\"yes\"><name>CurrentConnectionIDs</name><dataType>string</dataType></stateVariable>\n"
    "    <stateVariable sendEvents=\"no\"><name>A_ARG_TYPE_ProtocolInfo</name><dataType>string</dataType></stateVariable>\n"
    "    <stateVariable sendEvents=\"no\"><name>A_ARG_TYPE_ConnectionStatus</name><dataType>string</dataType>\n"
    "      <allowedValues><allowedValue>OK</allowedValue><allowedValue>ContentFormatMismatch</allowedValue><allowedValue>InsufficientBandwidth</allowedValue><allowedValue>UnreliableChannel</allowedValue><allowedValue>Unknown</allowedValue></allowedValues>\n"
    "    </stateVariable>\n"
    "    <stateVariable sendEvents=\"no\"><name>A_ARG_TYPE_AVTransportID</name><dataType>ui4</dataType></stateVariable>\n"
    "    <stateVariable sendEvents=\"no\"><name>A_ARG_TYPE_RcsID</name><dataType>ui4</dataType></stateVariable>\n"
    "    <stateVariable sendEvents=\"no\"><name>A_ARG_TYPE_ConnectionID</name><dataType>i4</dataType></stateVariable>\n"
    "    <stateVariable sendEvents=\"no\"><name>A_ARG_TYPE_ConnectionManager</name><dataType>string</dataType></stateVariable>\n"
    "    <stateVariable sendEvents=\"no\"><name>A_ARG_TYPE_Direction</name><dataType>string</dataType>\n"
    "      <allowedValues><allowedValue>Input</allowedValue><allowedValue>Output</allowedValue></allowedValues>\n"
    "    </stateVariable>\n"
    "  </serviceStateTable>\n"
    "</scpd>\n";

// X_MS_MediaReceiverRegistrar:1 SCPD (the three actions and the four evented counters).
const char* const kRgScpd =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
    "<scpd xmlns=\"urn:schemas-upnp-org:service-1-0\">\n"
    "  <specVersion><major>1</major><minor>0</minor></specVersion>\n"
    "  <actionList>\n"
    "    <action><name>IsAuthorized</name>\n"
    "      <argumentList>\n"
    "        <argument><name>DeviceID</name><direction>in</direction><relatedStateVariable>A_ARG_TYPE_DeviceID</relatedStateVariable></argument>\n"
    "        <argument><name>Result</name><direction>out</direction><relatedStateVariable>A_ARG_TYPE_Result</relatedStateVariable></argument>\n"
    "      </argumentList>\n"
    "    </action>\n"
    "    <action><name>RegisterDevice</name>\n"
    "      <argumentList>\n"
    "        <argument><name>RegistrationReqMsg</name><direction>in</direction><relatedStateVariable>A_ARG_TYPE_RegistrationReqMsg</relatedStateVariable></argument>\n"
    "        <argument><name>RegistrationRespMsg</name><direction>out</direction><relatedStateVariable>A_ARG_TYPE_RegistrationRespMsg</relatedStateVariable></argument>\n"
    "      </argumentList>\n"
    "    </action>\n"
    "    <action><name>IsValidated</name>\n"
    "      <argumentList>\n"
    "        <argument><name>DeviceID</name><direction>in</direction><relatedStateVariable>A_ARG_TYPE_DeviceID</relatedStateVariable></argument>\n"
    "        <argument><name>Result</name><direction>out</direction><relatedStateVariable>A_ARG_TYPE_Result</relatedStateVariable></argument>\n"
    "      </argumentList>\n"
    "    </action>\n"
    "  </actionList>\n"
    "  <serviceStateTable>\n"
    "    <stateVariable sendEvents=\"no\"><name>A_ARG_TYPE_DeviceID</name><dataType>string</dataType></stateVariable>\n"
    "    <stateVariable sendEvents=\"no\"><name>A_ARG_TYPE_RegistrationReqMsg</name><dataType>bin.base64</dataType></stateVariable>\n"
    "    <stateVariable sendEvents=\"no\"><name>A_ARG_TYPE_RegistrationRespMsg</name><dataType>bin.base64</dataType></stateVariable>\n"
    "    <stateVariable sendEvents=\"no\"><name>A_ARG_TYPE_Result</name><dataType>int</dataType></stateVariable>\n"
    "    <stateVariable sendEvents=\"yes\"><name>AuthorizationGrantedUpdateID</name><dataType>ui4</dataType></stateVariable>\n"
    "    <stateVariable sendEvents=\"yes\"><name>AuthorizationDeniedUpdateID</name><dataType>ui4</dataType></stateVariable>\n"
    "    <stateVariable sendEvents=\"yes\"><name>ValidationSucceededUpdateID</name><dataType>ui4</dataType></stateVariable>\n"
    "    <stateVariable sendEvents=\"yes\"><name>ValidationRevokedUpdateID</name><dataType>ui4</dataType></stateVariable>\n"
    "  </serviceStateTable>\n"
    "</scpd>\n";

// Pull <name>value</name> out of an action request document (the spike's proven walker).
std::string actionArg(IXML_Document* doc, const char* name)
{
    IXML_NodeList* list = ixmlDocument_getElementsByTagName(doc, name);
    if (!list)
        return {};
    IXML_Node* node = ixmlNodeList_item(list, 0);
    ixmlNodeList_free(list);
    if (!node)
        return {};
    IXML_Node* text = ixmlNode_getFirstChild(node);
    if (!text)
        return {};
    const char* v = ixmlNode_getNodeValue(text);
    return v ? std::string(v) : std::string();
}

void actionError(UpnpActionRequest* ar, int code, const char* text)
{
    UpnpActionRequest_set_ErrCode(ar, code);
    UpnpActionRequest_set_ActionResult(ar, nullptr);
    UpnpActionRequest_strcpy_ErrStr(ar, text);
}

QString xmlEscape(const QString& s)
{
    return DlnaContentDirectory::escape(s);
}

} // namespace

// ── pupnp callbacks (worker threads; Core only) ─────────────────────────────────────────

void handleAction(DlnaServerCore* core, UpnpActionRequest* request);
void handleGetVar(DlnaServerCore* core, UpnpStateVarRequest* request);
void handleSubscribe(DlnaServerCore* core, UpnpSubscriptionRequest* request);

namespace {

int deviceCallback(Upnp_EventType type, void* event, void* cookie)
{
    auto* core = static_cast<DlnaServerCore*>(cookie);
    switch (type) {
    case UPNP_CONTROL_ACTION_REQUEST:
        handleAction(core, static_cast<UpnpActionRequest*>(event));
        break;
    case UPNP_CONTROL_GET_VAR_REQUEST:
        handleGetVar(core, static_cast<UpnpStateVarRequest*>(event));
        break;
    case UPNP_EVENT_SUBSCRIPTION_REQUEST:
        handleSubscribe(core, static_cast<UpnpSubscriptionRequest*>(event));
        break;
    default:
        break;
    }
    return UPNP_E_SUCCESS;
}

} // namespace

// ── construction / wiring ─────────────────────────────────────────────────────────────────

DlnaServer::DlnaServer(QObject* parent) : QObject(parent)
{
    m_core = std::make_shared<DlnaServerCore>();
    m_core->friendlyName = QStringLiteral("Colosseum on %1").arg([]() {
        QString host = QSysInfo::machineHostName();
        if (host.isEmpty())
            host = qEnvironmentVariable("COMPUTERNAME");
        return host.isEmpty() ? QStringLiteral("PC") : host;
    }());
    m_core->modelNumber = QString::fromLatin1(COLOSSEUM_VERSION);
    m_core->cdScpd = QByteArray(kCdScpd);
    m_core->cmScpd = QByteArray(kCmScpd);
    m_core->mrrScpd = QByteArray(kRgScpd);
    loadIconAndScpdBytes();
    m_ownSettings = std::make_unique<QSettings>();
    m_settings = m_ownSettings.get();

    m_pollTimer.setInterval(1000);
    connect(&m_pollTimer, &QTimer::timeout, this, &DlnaServer::pollInterface);
    m_notifyTimer.setSingleShot(true);
    connect(&m_notifyTimer, &QTimer::timeout, this, &DlnaServer::notifySystemUpdateId);
}

// Stable device identity, created once in the ACTIVE settings store (tests inject their own;
// Kodi persists the same way).
void DlnaServer::ensureUdn()
{
    QString udn = m_settings->value(QStringLiteral("dlnaSharing/uuid")).toString();
    if (!udn.startsWith(QLatin1String("uuid:"))) {
        udn = QStringLiteral("uuid:") + QUuid::createUuid().toString(QUuid::WithoutBraces);
        m_settings->setValue(QStringLiteral("dlnaSharing/uuid"), udn);
        m_settings->sync();
    }
    m_core->udn = udn.toLatin1();
}

DlnaServer::~DlnaServer()
{
    if (m_running || m_busy)
        stopForQuit();
    if (m_worker.joinable())
        m_worker.join();
}

void DlnaServer::loadIconAndScpdBytes()
{
    QFile icon48(QStringLiteral(":/dlna/icons/colosseum-48.png"));
    if (icon48.open(QIODevice::ReadOnly))
        m_core->icon48 = icon48.readAll();
    QFile icon120(QStringLiteral(":/dlna/icons/colosseum-120.png"));
    if (icon120.open(QIODevice::ReadOnly))
        m_core->icon120 = icon120.readAll();
}

void DlnaServer::setSnapshotProvider(DlnaServerCore::SnapshotProvider provider)
{
    m_core->provider = std::move(provider);
}

void DlnaServer::setSettings(QSettings* settings)
{
    m_settings = settings;
    m_ownSettings.reset();
}

void DlnaServer::setForcedInterface(const DlnaNetAdapter& adapter)
{
    m_forcedInterface = true;
    m_boundIfName = adapter.ifName;
}

QString DlnaServer::friendlyName() const
{
    return m_core->friendlyName;
}

// ── start / stop state machine ───────────────────────────────────────────────────────────

void DlnaServer::setHomeAdapterProvider(HomeAdapterProvider provider)
{
    m_homeProvider = std::move(provider);
    m_testNetwork = bool(m_homeProvider);
}

void DlnaServer::setPollIntervalMs(int ms)
{
    m_pollTimer.setInterval(ms);
}

void DlnaServer::setWriteIdleTimeoutSeconds(int seconds)
{
    m_writeIdleSeconds = seconds;
}

std::optional<DlnaNetAdapter> DlnaServer::homeAdapter() const
{
    return m_homeProvider ? m_homeProvider() : DlnaNetwork::pickHomeAdapter();
}

void DlnaServer::setError(const QString& message)
{
    if (m_error == message)
        return;
    m_error = message;
    emit errorChanged();
}

void DlnaServer::startPolling()
{
    if (!m_forcedInterface && !m_pollTimer.isActive())
        m_pollTimer.start();
}

bool DlnaServer::networkIdentificationSupported() const
{
#ifdef Q_OS_WIN
    return true;
#else
    return m_forcedInterface || m_testNetwork;
#endif
}

void DlnaServer::setApprovalRequired(bool required)
{
    if (m_approvalRequired == required)
        return;
    m_approvalRequired = required;
    emit approvalRequiredChanged();
}

QString DlnaServer::sharingBlock(const std::optional<DlnaNetAdapter>& home)
{
    setApprovalRequired(home && !home->networkId.isEmpty() && home->networkId != m_approvedNetwork);
    if (!home)
        return tr("No home network found");
    if (home->networkId.isEmpty())
        return tr("Sharing is paused because this network could not be identified.");
    if (m_approvalRequired)
        return tr("Approve this network to start sharing.");
    return {};
}

void DlnaServer::setEnabled(bool on)
{
    if (on && !m_forcedInterface) {
        const auto home = homeAdapter();
        if (!home || home->networkId.isEmpty()) {
            setError(sharingBlock(home));
            return;
        }
        if (m_enabled && home->networkId == m_approvedNetwork)
            return;
        if (m_running)
            beginStop();
        m_approvedNetwork = home->networkId;
        m_settings->setValue(QStringLiteral("dlnaSharing/approvedNetwork"), m_approvedNetwork);
    } else if (on == m_enabled) {
        return;
    }
    const bool changed = on != m_enabled;
    m_enabled = on;
    if (!on) {
        m_approvedNetwork.clear();
        m_settings->remove(QStringLiteral("dlnaSharing/approvedNetwork"));
    }
    setApprovalRequired(false);
    m_settings->setValue(QStringLiteral("dlnaSharing/enabled"), on);
    m_settings->sync();
    if (changed)
        emit enabledChanged();
    if (on) {
        startPolling();
        if (m_busy)
            m_restartAfterStop = true; // a stop is winding down; come back after it
        else if (!m_running)
            beginStart();
    } else {
        m_pollTimer.stop();
        m_restartAfterStop = false;
        setError(QString()); // switched off on purpose: "No home network" no longer applies
        if (m_running || m_busy)
            beginStop();
    }
}

void DlnaServer::maybeStartFromSettings()
{
    if (networkIdentificationSupported()
        && m_settings->value(QStringLiteral("dlnaSharing/enabled"), false).toBool()) {
        m_approvedNetwork = m_settings->value(QStringLiteral("dlnaSharing/approvedNetwork")).toString();
        m_enabled = true;
        emit enabledChanged();
        startPolling(); // no network at boot is not the end: the poll resumes sharing
        beginStart();
    }
}

void DlnaServer::beginStart()
{
    if (m_busy || m_running || m_stopForQuit)
        return; // a stop is winding down (onStopped() restarts) or sharing is already up
    if (!m_core->provider)
        return;
    ensureUdn();

    DlnaNetAdapter adapter;
    if (m_forcedInterface) {
        // The test lane binds the forced adapter by name; no home-network guesswork.
        const QList<DlnaNetAdapter> all = DlnaNetwork::enumerateAdapters();
        for (const DlnaNetAdapter& a : all) {
            if (a.ifName == m_boundIfName) {
                adapter = a;
                break;
            }
        }
        if (adapter.ifName.isEmpty()) {
            setError(QStringLiteral("Forced interface not present"));
            return;
        }
    } else {
        const auto home = homeAdapter();
        const QString block = sharingBlock(home);
        if (!block.isEmpty()) {
            setError(block);
            return;
        }
        adapter = *home;
    }
    m_restartAfterStop = false;
    m_core->networkApproved = {};
    if (!m_forcedInterface && !m_testNetwork) {
        m_core->networkApproved = [ifName = adapter.ifName, identity = adapter.networkId] {
            return DlnaNetwork::networkIdentity(ifName) == identity;
        };
    }
    m_busy = true;
    emit busyChanged();
    const quint16 savedPort =
        quint16(m_settings->value(QStringLiteral("dlnaSharing/port"), 0).toInt());
    if (m_worker.joinable())
        m_worker.join();
    m_worker = std::thread(&DlnaServer::startWorker, this, adapter, savedPort);
}

void DlnaServer::startWorker(const DlnaNetAdapter& adapter, quint16 tryPort)
{
    const std::string ifNameAnsi = adapter.ifName.toLocal8Bit().toStdString();
    int rc = UpnpInit2(ifNameAnsi.c_str(), tryPort);
    if (rc != UPNP_E_SUCCESS && tryPort != 0)
        rc = UpnpInit2(ifNameAnsi.c_str(), 0); // Kodi's fallback: saved port taken -> random
    if (rc != UPNP_E_SUCCESS) {
        const int code = rc;
        QMetaObject::invokeMethod(
            this, [this, code] { onStartFailed(QString::fromLatin1(UpnpGetErrorMessage(code))); },
            Qt::QueuedConnection);
        return;
    }
    UpnpSetWebServerWriteIdleTimeout(m_writeIdleSeconds);

    // Trust, then verify: pupnp binds the LAST IPv4 of the adapter it matched, so the address
    // it really listens on must be the one the picker predicted and (in production) a
    // private one. Anything else - an adapter that grew a public or link-local secondary, a
    // VPN that slipped through - never gets advertised.
    const QString boundIp = QString::fromLatin1(UpnpGetServerIpAddress());
    if (boundIp != adapter.ip
        || (!m_forcedInterface && !m_testNetwork && !DlnaNetwork::isPrivateIpv4(boundIp))) {
        UpnpFinish();
        const QString message =
            QStringLiteral("Not sharing: the network adapter bound %1, not a home network address")
                .arg(boundIp);
        QMetaObject::invokeMethod(this, [this, message] { onStartFailed(message); },
                                  Qt::QueuedConnection);
        return;
    }

    if (m_core->networkApproved && !m_core->networkApproved()) {
        UpnpFinish();
        QMetaObject::invokeMethod(this, [this] {
            onStartFailed(tr("The network changed before sharing could start."));
        }, Qt::QueuedConnection);
        return;
    }

    m_core->baseUrl = QStringLiteral("http://%1:%2")
                          .arg(boundIp, QString::number(UpnpGetServerPort()));
    DlnaMediaFiles::install(m_core.get());
    m_core->serving.store(true);
    m_core->deviceHandle = -1;
    const QByteArray desc = buildDescription(*m_core);
    UpnpDevice_Handle handle = -1;
    rc = UpnpRegisterRootDevice2(UPNPREG_BUF_DESC, desc.constData(), size_t(desc.size()), 1,
                                 deviceCallback, m_core.get(), &handle);
    if (rc != UPNP_E_SUCCESS) {
        m_core->serving.store(false);
        UpnpFinish();
        QMetaObject::invokeMethod(
            this, [this, rc] { onStartFailed(QString::fromLatin1(UpnpGetErrorMessage(rc))); },
            Qt::QueuedConnection);
        return;
    }
    m_core->deviceHandle.store(handle);
    // Bound what a hostile or buggy LAN client can hold: GENA subscriptions expire after the
    // advertisement window and the table is small (a home has a handful of renderers).
    UpnpSetMaxSubscriptionTimeOut(handle, 1800);
    UpnpSetMaxSubscriptions(handle, 20);
    rc = m_core->acceptsRequests() ? UpnpSendAdvertisement(handle, 1800) : UPNP_E_INIT_FAILED;
    if (rc != UPNP_E_SUCCESS) {
        m_core->serving.store(false);
        UpnpUnRegisterRootDevice(handle);
        m_core->deviceHandle = -1;
        UpnpFinish();
        QMetaObject::invokeMethod(
            this, [this, rc] { onStartFailed(QString::fromLatin1(UpnpGetErrorMessage(rc))); },
            Qt::QueuedConnection);
        return;
    }
    const quint16 port = UpnpGetServerPort();
    QMetaObject::invokeMethod(
        this, [this, port, adapter] { onStarted(port, adapter); }, Qt::QueuedConnection);
}

void DlnaServer::beginStop(const QString& errorAfterStop)
{
    if (m_busy)
        return;
    m_busy = true; // from here on the GUI thread never touches pupnp (no UpnpNotify, no poll)
    m_core->serving.store(false);
    m_notifyTimer.stop();
    emit busyChanged();
    if (m_worker.joinable())
        m_worker.join();
    m_worker = std::thread([this, errorAfterStop] {
        stopWorker();
        QMetaObject::invokeMethod(this, [this, errorAfterStop] { onStopped(errorAfterStop); },
                                  Qt::QueuedConnection);
    });
}

void DlnaServer::stopWorker()
{
    m_core->serving.store(false);     // new vdir lookups stop answering before anything else
    m_core->revokeEpoch.fetch_add(1); // in-flight media reads abort on the next call
    const int handle = m_core->deviceHandle.exchange(-1);
    if (handle >= 0)
        UpnpUnRegisterRootDevice(handle); // sends the SSDP byebye
    // UpnpFinish stops the thread pools, THEN drops the virtual dirs. Removing them here would
    // edit pupnp's vdir list under the unlocked walk of a webserver thread.
    UpnpFinish();
}

void DlnaServer::onStarted(quint16 port, const DlnaNetAdapter& adapter)
{
    m_busy = false;
    emit busyChanged();
    m_running = true;
    emit runningChanged();
    m_restartAfterStop = false;
    m_boundIfName = adapter.ifName;
    m_boundNetworkId = adapter.networkId;
    m_boundIp = adapter.ip;
    m_networkLabel = adapter.label;
    emit networkLabelChanged();
    setError(QString()); // "No home network found" ends the moment sharing is really up
    m_settings->setValue(QStringLiteral("dlnaSharing/port"), int(port));
    m_settings->sync();
    if (!m_enabled)
        beginStop(); // switched off while starting
    else
        pollInterface();
}

void DlnaServer::onStartFailed(const QString& message)
{
    if (m_worker.joinable())
        m_worker.join();
    m_busy = false;
    emit busyChanged();
    if (m_enabled)
        setError(message); // the poll timer keeps trying while sharing stays enabled
}

void DlnaServer::onStopped(const QString& errorAfterStop)
{
    if (m_worker.joinable())
        m_worker.join();
    m_busy = false;
    m_running = false;
    emit busyChanged();
    emit runningChanged();
    if (m_settings)
        m_settings->setValue(QStringLiteral("dlnaSharing/systemUpdateId"),
                             int(m_core->provider ? m_core->provider()->systemUpdateId : 0));
    if (!errorAfterStop.isEmpty())
        setError(errorAfterStop);
    if (m_restartAfterStop && m_enabled && !m_stopForQuit) {
        m_restartAfterStop = false;
        beginStart();
    }
}

void DlnaServer::pollInterface()
{
    if (!m_enabled || m_busy || m_stopForQuit || m_forcedInterface)
        return;
    if (!m_running) {
        beginStart();
        return;
    }
    const auto home = homeAdapter();
    const QString block = sharingBlock(home);
    if (!block.isEmpty()) {
        beginStop(block);
        return;
    }
    if (home->networkId != m_boundNetworkId || home->ifName != m_boundIfName
        || home->ip != m_boundIp) {
        // Adapter changed (Wi-Fi dropped, moved to Ethernet) or the same adapter took a new
        // address (DHCP renewal): byebye, then re-advertise from the new one.
        m_restartAfterStop = true;
        beginStop();
    } else if (home->label != m_networkLabel) {
        m_networkLabel = home->label;
        emit networkLabelChanged();
    }
}

void DlnaServer::stopForQuit()
{
    m_stopForQuit = true;
    m_restartAfterStop = false;
    m_enabled = false;
    m_pollTimer.stop();
    m_notifyTimer.stop();
    if (m_worker.joinable())
        m_worker.join();
    if (m_running || m_core->deviceHandle.load() >= 0) {
        // Synchronous teardown: aboutToQuit must complete before owners die.
        std::thread([this] { stopWorker(); }).join();
        m_running = false;
        m_busy = false;
        emit runningChanged();
        emit busyChanged();
    }
    if (m_settings && m_core->provider)
        m_settings->setValue(QStringLiteral("dlnaSharing/systemUpdateId"),
                             int(m_core->provider()->systemUpdateId));
}

// ── snapshot changes + GENA ──────────────────────────────────────────────────────────────

void DlnaServer::handleSnapshotChanged()
{
    if (!m_core->provider)
        return;
    const auto snap = m_core->provider();
    if (snap->itemCount != m_itemCount) {
        m_itemCount = snap->itemCount;
        emit itemCountChanged();
    }
    if (snap->typeOrder != m_shareTypes) {
        m_shareTypes = snap->typeOrder;
        emit shareTypesChanged();
    }
    m_settings->setValue(QStringLiteral("dlnaSharing/systemUpdateId"), int(snap->systemUpdateId));
    if (m_running && !m_busy) { // never notify into a server that is stopping
        const qint64 now = QDateTime::currentMSecsSinceEpoch();
        if (now - m_lastNotifyMs >= 2000)
            notifySystemUpdateId();
        else if (!m_notifyTimer.isActive())
            m_notifyTimer.start(int(2000 - (now - m_lastNotifyMs) + 50));
    }
}

void DlnaServer::notifySystemUpdateId()
{
    const int handle = m_core->deviceHandle.load();
    if (!m_running || m_busy || handle < 0 || !m_core->provider || !m_core->acceptsRequests())
        return;
    const auto snap = m_core->provider();
    m_containerUpdateCounter += 1;
    const QString containerIds =
        QStringLiteral("0,%1").arg(m_containerUpdateCounter);
    const char* names[2] = {"SystemUpdateID", "ContainerUpdateIDs"};
    const QByteArray id = QByteArray::number(snap->systemUpdateId);
    const QByteArray cids = containerIds.toLatin1();
    const char* values[2] = {id.constData(), cids.constData()};
    UpnpNotify(handle, m_core->udn.constData(), kCdId, names, values, 2);
    m_lastNotifyMs = QDateTime::currentMSecsSinceEpoch();
}

// ── device description ───────────────────────────────────────────────────────────────────

QByteArray DlnaServer::buildDescription(const DlnaServerCore& core)
{
    // Kodi-like identity: MediaServer:1 with DMS-1.50 X_DLNADOC, dlna namespace on the root,
    // PNG icons from the vdir, no presentationURL. Relative service URLs — pupnp rewrites the
    // URLBase from the bound address (BUF_DESC + config_baseURL=1). specVersion 1.0 like Kodi:
    // pupnp emits URLBase and no BOOTID/CONFIGID headers, which a 1.1 description would
    // promise. Icon depth 24 is the DLNA device-icon table's value.
    static const char* tmpl =
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        "<root xmlns=\"urn:schemas-upnp-org:device-1-0\" "
        "xmlns:dlna=\"urn:schemas-dlna-org:device-1-0\">\n"
        "  <specVersion><major>1</major><minor>0</minor></specVersion>\n"
        "  <device>\n"
        "    <deviceType>urn:schemas-upnp-org:device:MediaServer:1</deviceType>\n"
        "    <friendlyName>%1</friendlyName>\n"
        "    <manufacturer>Colosseum</manufacturer>\n"
        "    <manufacturerURL>https://getcolosseum.world</manufacturerURL>\n"
        "    <modelDescription>Colosseum - DLNA Media Server</modelDescription>\n"
        "    <modelName>Colosseum</modelName>\n"
        "    <modelNumber>%2</modelNumber>\n"
        "    <UDN>%3</UDN>\n"
        "    <dlna:X_DLNADOC>DMS-1.50</dlna:X_DLNADOC>\n"
        "    <iconList>\n"
        "      <icon><mimetype>image/png</mimetype><width>48</width><height>48</height>"
        "<depth>24</depth><url>/icons/colosseum-48.png</url></icon>\n"
        "      <icon><mimetype>image/png</mimetype><width>120</width><height>120</height>"
        "<depth>24</depth><url>/icons/colosseum-120.png</url></icon>\n"
        "    </iconList>\n"
        "    <serviceList>\n"
        "      <service>\n"
        "        <serviceType>%4</serviceType>\n"
        "        <serviceId>%5</serviceId>\n"
        "        <SCPDURL>/scpd/cd.xml</SCPDURL>\n"
        "        <controlURL>/control/cd</controlURL>\n"
        "        <eventSubURL>/event/cd</eventSubURL>\n"
        "      </service>\n"
        "      <service>\n"
        "        <serviceType>%6</serviceType>\n"
        "        <serviceId>%7</serviceId>\n"
        "        <SCPDURL>/scpd/cm.xml</SCPDURL>\n"
        "        <controlURL>/control/cm</controlURL>\n"
        "        <eventSubURL>/event/cm</eventSubURL>\n"
        "      </service>\n"
        "      <service>\n"
        "        <serviceType>%8</serviceType>\n"
        "        <serviceId>%9</serviceId>\n"
        "        <SCPDURL>/scpd/mrr.xml</SCPDURL>\n"
        "        <controlURL>/control/mrr</controlURL>\n"
        "        <eventSubURL>/event/mrr</eventSubURL>\n"
        "      </service>\n"
        "    </serviceList>\n"
        "  </device>\n"
        "</root>\n";
    return QString(tmpl)
        .arg(xmlEscape(core.friendlyName), xmlEscape(core.modelNumber),
             QString::fromLatin1(core.udn), QLatin1String(kCdType), QLatin1String(kCdId),
             QLatin1String(kCmType), QLatin1String(kCmId), QLatin1String(kRgType),
             QLatin1String(kRgId))
        .toUtf8();
}


void handleAction(DlnaServerCore* core, UpnpActionRequest* ar)
{
    if (!core->acceptsRequests()) {
        actionError(ar, 501, "Sharing paused");
        return;
    }
    const char* service = UpnpActionRequest_get_ServiceID_cstr(ar);
    const char* action = UpnpActionRequest_get_ActionName_cstr(ar);
    IXML_Document* req = UpnpActionRequest_get_ActionRequest(ar);
    if (!service || !action || !req) {
        actionError(ar, 402, "Invalid args");
        return;
    }
    const auto snap = core->provider();

    if (strcmp(service, kCdId) == 0) {
        if (strcmp(action, "Browse") == 0) {
            const std::string flag = actionArg(req, "BrowseFlag");
            const std::string sort = actionArg(req, "SortCriteria");
            DlnaContentDirectory::BrowseRequest br;
            br.objectId = QString::fromStdString(actionArg(req, "ObjectID"));
            br.metadata = flag == "BrowseMetadata";
            br.filter = QString::fromStdString(actionArg(req, "Filter"));
            const QString startS = QString::fromStdString(actionArg(req, "StartingIndex"));
            const QString countS = QString::fromStdString(actionArg(req, "RequestedCount"));
            // ObjectID, BrowseFlag, StartingIndex and RequestedCount are required in-arguments
            // (Filter and SortCriteria may be empty): absent or empty is Invalid Args.
            if (br.objectId.isEmpty() || startS.isEmpty() || countS.isEmpty()
                || (flag != "BrowseMetadata" && flag != "BrowseDirectChildren")) {
                actionError(ar, 402, "Invalid args");
                return;
            }
            bool okStart = false, okCount = false;
            const quint64 start = startS.toULongLong(&okStart, 10);
            const quint64 count = countS.toULongLong(&okCount, 10);
            // Both are ui4: anything from 0 to 2^32-1 is valid (browse() clamps in 64 bits).
            if (!okStart || !okCount || start > 0xFFFFFFFFull || count > 0xFFFFFFFFull) {
                actionError(ar, 402, "Invalid args");
                return;
            }
            br.startingIndex = quint32(start);
            br.requestedCount = quint32(count);
            // Kodi validates sort syntax; we only APPLY dc:title (the one capability we
            // advertise). Well-formed unknown criteria are accepted and ignored, exactly
            // Kodi's behaviour.
            const QString sortQ = QString::fromStdString(sort).trimmed();
            if (!sortQ.isEmpty()) {
                bool wellFormed = true;
                const QStringList terms =
                    sortQ.split(QLatin1Char(','), Qt::KeepEmptyParts);
                for (const QString& rawTerm : terms) {
                    const QString term = rawTerm.trimmed();
                    if (term.size() < 2
                        || (term.at(0) != QLatin1Char('+') && term.at(0) != QLatin1Char('-'))) {
                        wellFormed = false;
                        break;
                    }
                }
                if (!wellFormed) {
                    actionError(ar, 709, "Unsupported or invalid sort criteria");
                    return;
                }
                // Descending only when dc:title itself is asked for descending; "-dc:date"
                // (or any other unapplied criterion) must not flip the title order. The first
                // dc:title term wins.
                for (const QString& rawTerm : terms) {
                    const QString term = rawTerm.trimmed();
                    if (term == QLatin1String("+dc:title") || term == QLatin1String("-dc:title")) {
                        br.sortDescending = term.at(0) == QLatin1Char('-');
                        break;
                    }
                }
            }
            const DlnaContentDirectory::BrowseResponse out =
                DlnaContentDirectory::browse(*snap, core->baseUrl, br);
            if (!out.ok) {
                actionError(ar, out.errorCode,
                            out.errorCode == 701 ? "No such object" : "Invalid args");
                return;
            }
            IXML_Document* resp = nullptr;
            UpnpAddToActionResponse(&resp, "Browse", kCdType, "Result",
                                    out.didl.toUtf8().constData());
            UpnpAddToActionResponse(&resp, "Browse", kCdType, "NumberReturned",
                                    QByteArray::number(out.numberReturned).constData());
            UpnpAddToActionResponse(&resp, "Browse", kCdType, "TotalMatches",
                                    QByteArray::number(out.totalMatches).constData());
            UpnpAddToActionResponse(&resp, "Browse", kCdType, "UpdateID",
                                    QByteArray::number(snap->systemUpdateId).constData());
            UpnpActionRequest_set_ActionResult(ar, resp);
            UpnpActionRequest_set_ErrCode(ar, UPNP_E_SUCCESS);
        } else if (strcmp(action, "GetSystemUpdateID") == 0) {
            IXML_Document* resp = nullptr;
            UpnpAddToActionResponse(&resp, "GetSystemUpdateID", kCdType, "Id",
                                    QByteArray::number(snap->systemUpdateId).constData());
            UpnpActionRequest_set_ActionResult(ar, resp);
            UpnpActionRequest_set_ErrCode(ar, UPNP_E_SUCCESS);
        } else if (strcmp(action, "GetSearchCapabilities") == 0) {
            IXML_Document* resp = nullptr;
            UpnpAddToActionResponse(&resp, "GetSearchCapabilities", kCdType, "SearchCaps", "");
            UpnpActionRequest_set_ActionResult(ar, resp);
            UpnpActionRequest_set_ErrCode(ar, UPNP_E_SUCCESS);
        } else if (strcmp(action, "GetSortCapabilities") == 0) {
            // The one criterion every listing already honours (DlnaLibrary sorts by title).
            IXML_Document* resp = nullptr;
            UpnpAddToActionResponse(&resp, "GetSortCapabilities", kCdType, "SortCaps",
                                    "dc:title");
            UpnpActionRequest_set_ActionResult(ar, resp);
            UpnpActionRequest_set_ErrCode(ar, UPNP_E_SUCCESS);
        } else {
            actionError(ar, 401, "Invalid Action");
        }
        return;
    }

    if (strcmp(service, kCmId) == 0) {
        if (strcmp(action, "GetProtocolInfo") == 0) {
            const QString source =
                DlnaContentDirectory::sourceProtocolInfos(*snap).join(QLatin1Char(','));
            const QByteArray src = source.toLatin1();
            IXML_Document* resp = nullptr;
            UpnpAddToActionResponse(&resp, "GetProtocolInfo", kCmType, "Source",
                                    src.constData());
            UpnpAddToActionResponse(&resp, "GetProtocolInfo", kCmType, "Sink", "");
            UpnpActionRequest_set_ActionResult(ar, resp);
            UpnpActionRequest_set_ErrCode(ar, UPNP_E_SUCCESS);
        } else if (strcmp(action, "GetCurrentConnectionIDs") == 0) {
            IXML_Document* resp = nullptr;
            UpnpAddToActionResponse(&resp, "GetCurrentConnectionIDs", kCmType, "ConnectionIDs",
                                    "0");
            UpnpActionRequest_set_ActionResult(ar, resp);
            UpnpActionRequest_set_ErrCode(ar, UPNP_E_SUCCESS);
        } else if (strcmp(action, "GetCurrentConnectionInfo") == 0) {
            if (actionArg(req, "ConnectionID") != "0") {
                actionError(ar, 706, "No such connection");
                return;
            }
            // Kodi's fixed values: no RCS, no AVTransport, wildcard protocol, output, unknown.
            IXML_Document* resp = nullptr;
            UpnpAddToActionResponse(&resp, "GetCurrentConnectionInfo", kCmType, "RCSID", "-1");
            UpnpAddToActionResponse(&resp, "GetCurrentConnectionInfo", kCmType, "AVTransportID",
                                    "-1");
            UpnpAddToActionResponse(&resp, "GetCurrentConnectionInfo", kCmType, "ProtocolInfo",
                                    "http-get:*:*:*");
            UpnpAddToActionResponse(&resp, "GetCurrentConnectionInfo", kCmType,
                                    "PeerConnectionManager", "");
            UpnpAddToActionResponse(&resp, "GetCurrentConnectionInfo", kCmType,
                                    "PeerConnectionID", "-1");
            UpnpAddToActionResponse(&resp, "GetCurrentConnectionInfo", kCmType, "Direction",
                                    "Output");
            UpnpAddToActionResponse(&resp, "GetCurrentConnectionInfo", kCmType, "Status",
                                    "Unknown");
            UpnpActionRequest_set_ActionResult(ar, resp);
            UpnpActionRequest_set_ErrCode(ar, UPNP_E_SUCCESS);
        } else {
            actionError(ar, 401, "Invalid Action");
        }
        return;
    }

    if (strcmp(service, kRgId) == 0) {
        // Kodi's constants: every device is authorized and validated; registration is empty.
        if (strcmp(action, "IsAuthorized") == 0 || strcmp(action, "IsValidated") == 0) {
            IXML_Document* resp = nullptr;
            UpnpAddToActionResponse(&resp, action, kRgType, "Result", "1");
            UpnpActionRequest_set_ActionResult(ar, resp);
            UpnpActionRequest_set_ErrCode(ar, UPNP_E_SUCCESS);
        } else if (strcmp(action, "RegisterDevice") == 0) {
            IXML_Document* resp = nullptr;
            UpnpAddToActionResponse(&resp, "RegisterDevice", kRgType, "RegistrationRespMsg", "");
            UpnpActionRequest_set_ActionResult(ar, resp);
            UpnpActionRequest_set_ErrCode(ar, UPNP_E_SUCCESS);
        } else {
            actionError(ar, 401, "Invalid Action");
        }
        return;
    }

    actionError(ar, 401, "Invalid Action");
}

void handleGetVar(DlnaServerCore* core, UpnpStateVarRequest* sv)
{
    const char* var = UpnpStateVarRequest_get_StateVarName_cstr(sv);
    if (!var || !core->acceptsRequests()) {
        UpnpStateVarRequest_set_ErrCode(sv, 404);
        return;
    }
    const auto snap = core->provider();
    QByteArray value;
    if (strcmp(var, "SystemUpdateID") == 0)
        value = QByteArray::number(snap->systemUpdateId);
    else if (strcmp(var, "ContainerUpdateIDs") == 0)
        value = QByteArray("");
    else if (strcmp(var, "SourceProtocolInfo") == 0)
        value = DlnaContentDirectory::sourceProtocolInfos(*snap).join(QLatin1Char(','))
                    .toLatin1();
    else if (strcmp(var, "SinkProtocolInfo") == 0)
        value = "";
    else if (strcmp(var, "CurrentConnectionIDs") == 0)
        value = "0";
    else if (strcmp(var, "AuthorizationGrantedUpdateID") == 0
             || strcmp(var, "AuthorizationDeniedUpdateID") == 0
             || strcmp(var, "ValidationSucceededUpdateID") == 0
             || strcmp(var, "ValidationRevokedUpdateID") == 0)
        value = "0";
    else {
        UpnpStateVarRequest_set_ErrCode(sv, 404);
        return;
    }
    static thread_local QByteArray stableValue;
    stableValue = value;
    UpnpStateVarRequest_set_CurrentVal(sv, stableValue.data());
    UpnpStateVarRequest_set_ErrCode(sv, UPNP_E_SUCCESS);
}

void handleSubscribe(DlnaServerCore* core, UpnpSubscriptionRequest* sr)
{
    const char* serviceId = UpnpSubscriptionRequest_get_ServiceId_cstr(sr);
    const char* udn = UpnpSubscriptionRequest_get_UDN_cstr(sr);
    const char* sid = UpnpSubscriptionRequest_get_SID_cstr(sr);
    if (!serviceId || !udn || !sid || !core->acceptsRequests())
        return; // the lib already answered; nothing sane to accept into
    const auto snap = core->provider();
    if (strcmp(serviceId, kCdId) == 0) {
        const QByteArray id = QByteArray::number(snap->systemUpdateId);
        const char* names[2] = {"SystemUpdateID", "ContainerUpdateIDs"};
        const char* values[2] = {id.constData(), ""};
        UpnpAcceptSubscription(core->deviceHandle.load(), udn, serviceId, names, values, 2,
                               sid);
    } else if (strcmp(serviceId, kCmId) == 0) {
        const QByteArray source =
            DlnaContentDirectory::sourceProtocolInfos(*snap).join(QLatin1Char(',')).toLatin1();
        const char* names[3] = {"SourceProtocolInfo", "SinkProtocolInfo",
                                "CurrentConnectionIDs"};
        const char* values[3] = {source.constData(), "", "0"};
        UpnpAcceptSubscription(core->deviceHandle.load(), udn, serviceId, names, values, 3,
                               sid);
    } else if (strcmp(serviceId, kRgId) == 0) {
        const char* names[4] = {"AuthorizationGrantedUpdateID", "AuthorizationDeniedUpdateID",
                                "ValidationSucceededUpdateID", "ValidationRevokedUpdateID"};
        const char* values[4] = {"0", "0", "0", "0"};
        UpnpAcceptSubscription(core->deviceHandle.load(), udn, serviceId, names, values, 4,
                               sid);
    }
}
