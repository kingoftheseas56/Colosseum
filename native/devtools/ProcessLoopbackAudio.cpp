#include "ProcessLoopbackAudio.h"

#include <QDebug>
#include <QLocalServer>
#include <QLocalSocket>
#include <QUuid>
#include <QWinEventNotifier>

#include <qt_windows.h>
#include <audioclient.h>
#include <audioclientactivationparams.h>
#include <mmdeviceapi.h>
#include <wrl.h>

using Microsoft::WRL::ClassicCom;
using Microsoft::WRL::ComPtr;
using Microsoft::WRL::FtmBase;
using Microsoft::WRL::Make;
using Microsoft::WRL::RuntimeClass;
using Microsoft::WRL::RuntimeClassFlags;

namespace {
constexpr int BytesPerFrame = ProcessLoopbackAudio::Channels * sizeof(qint16);

class Activation final : public RuntimeClass<RuntimeClassFlags<ClassicCom>, IActivateAudioInterfaceCompletionHandler, FtmBase>
{
public:
    ~Activation() override
    {
        if (event)
            CloseHandle(event);
    }

    HRESULT STDMETHODCALLTYPE ActivateCompleted(IActivateAudioInterfaceAsyncOperation *operation) override
    {
        ComPtr<IUnknown> result;
        HRESULT activation = E_FAIL;
        status = operation->GetActivateResult(&activation, result.GetAddressOf());
        if (SUCCEEDED(status))
            status = FAILED(activation) ? activation : result.As(&client);
        SetEvent(event);
        return S_OK;
    }

    HANDLE event = CreateEventW(nullptr, TRUE, FALSE, nullptr);
    HRESULT status = E_FAIL;
    ComPtr<IAudioClient> client;
};

HRESULT openLoopback(DWORD processId, ComPtr<IAudioClient> &client)
{
    auto completion = Make<Activation>();
    if (!completion || !completion->event)
        return E_OUTOFMEMORY;

    AUDIOCLIENT_ACTIVATION_PARAMS params{};
    params.ActivationType = AUDIOCLIENT_ACTIVATION_TYPE_PROCESS_LOOPBACK;
    params.ProcessLoopbackParams.TargetProcessId = processId;
    params.ProcessLoopbackParams.ProcessLoopbackMode = PROCESS_LOOPBACK_MODE_INCLUDE_TARGET_PROCESS_TREE;
    PROPVARIANT request{};
    request.vt = VT_BLOB;
    request.blob.cbSize = sizeof(params);
    request.blob.pBlobData = reinterpret_cast<BYTE *>(&params);
    ComPtr<IActivateAudioInterfaceAsyncOperation> operation;
    const HRESULT status = ActivateAudioInterfaceAsync(VIRTUAL_AUDIO_DEVICE_PROCESS_LOOPBACK,
        __uuidof(IAudioClient), &request, completion.Get(), operation.GetAddressOf());
    if (FAILED(status))
        return status;
    if (WaitForSingleObject(completion->event, 5000) != WAIT_OBJECT_0)
        return HRESULT_FROM_WIN32(ERROR_TIMEOUT);

    client = completion->client;
    return completion->status;
}
}

struct ProcessLoopbackAudio::Capture
{
    ~Capture()
    {
        notifier.reset();
        if (started)
            client->Stop();
        packets.Reset();
        client.Reset();
        if (sampleEvent)
            CloseHandle(sampleEvent);
        if (comInitialized)
            CoUninitialize();
    }

    QLocalServer server;
    QLocalSocket *socket = nullptr;
    std::unique_ptr<QWinEventNotifier> notifier;
    ComPtr<IAudioClient> client;
    ComPtr<IAudioCaptureClient> packets;
    HANDLE sampleEvent = nullptr;
    bool comInitialized = false;
    bool started = false;
};

ProcessLoopbackAudio::ProcessLoopbackAudio(quint32 processId)
    : m_processId(processId)
{
}

ProcessLoopbackAudio::~ProcessLoopbackAudio() = default;

void ProcessLoopbackAudio::initialize()
{
    m_capture = std::make_unique<Capture>();
    auto &capture = *m_capture;
    HRESULT status = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    if (SUCCEEDED(status)) {
        capture.comInitialized = true;
        status = openLoopback(m_processId, capture.client);
    }

    WAVEFORMATEX pcm{};
    pcm.wFormatTag = WAVE_FORMAT_PCM;
    pcm.nChannels = Channels;
    pcm.nSamplesPerSec = SampleRate;
    pcm.wBitsPerSample = 16;
    pcm.nBlockAlign = BytesPerFrame;
    pcm.nAvgBytesPerSec = SampleRate * BytesPerFrame;
    if (SUCCEEDED(status)) {
        status = capture.client->Initialize(AUDCLNT_SHAREMODE_SHARED,
            AUDCLNT_STREAMFLAGS_LOOPBACK | AUDCLNT_STREAMFLAGS_EVENTCALLBACK |
            AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM, 0, 0, &pcm, nullptr);
    }
    if (SUCCEEDED(status))
        status = capture.client->GetService(IID_PPV_ARGS(capture.packets.GetAddressOf()));
    if (SUCCEEDED(status)) {
        capture.sampleEvent = CreateEventW(nullptr, FALSE, FALSE, nullptr);
        status = capture.sampleEvent ? capture.client->SetEventHandle(capture.sampleEvent)
                                     : HRESULT_FROM_WIN32(GetLastError());
    }
    if (FAILED(status)) {
        qWarning() << "Dock video process audio initialization failed" << Qt::hex << status;
        emit failed();
        return;
    }

    connect(&capture.server, &QLocalServer::newConnection, this, &ProcessLoopbackAudio::start);
    capture.server.setSocketOptions(QLocalServer::UserAccessOption);
    if (!capture.server.listen(QStringLiteral("Colosseum-recording-")
                               + QUuid::createUuid().toString(QUuid::WithoutBraces))) {
        qWarning() << "Dock video audio pipe failed" << capture.server.errorString();
        emit failed();
        return;
    }
    emit ready(capture.server.fullServerName());
}

void ProcessLoopbackAudio::start()
{
    auto &capture = *m_capture;
    capture.socket = capture.server.nextPendingConnection();
    capture.server.close();
    if (!capture.socket || FAILED(capture.client->Start())) {
        emit failed();
        return;
    }
    capture.started = true;
    capture.notifier = std::make_unique<QWinEventNotifier>(capture.sampleEvent);
    connect(capture.notifier.get(), &QWinEventNotifier::activated,
            this, &ProcessLoopbackAudio::drain);
}

void ProcessLoopbackAudio::drain()
{
    auto &capture = *m_capture;
    if (capture.socket->state() != QLocalSocket::ConnectedState) {
        // FFmpeg closes the pipe when it has finished muxing.
        capture.notifier->setEnabled(false);
        return;
    }
    UINT32 frames = 0;
    HRESULT status = capture.packets->GetNextPacketSize(&frames);
    while (SUCCEEDED(status) && frames != 0) {
        BYTE *pcm = nullptr;
        DWORD flags = 0;
        status = capture.packets->GetBuffer(&pcm, &frames, &flags, nullptr, nullptr);
        if (FAILED(status) || frames == 0)
            break;

        const auto size = qsizetype(frames) * BytesPerFrame;
        const QByteArray bytes = (flags & AUDCLNT_BUFFERFLAGS_SILENT)
            ? QByteArray(size, '\0') : QByteArray(reinterpret_cast<const char *>(pcm), size);
        status = capture.packets->ReleaseBuffer(frames);
        // FFmpeg starts reading at the muxer's pace after its hardware encoder initializes.
        // Bound queued audio while allowing the recorder's startup timeout to do its job.
        if (capture.socket->bytesToWrite() > SampleRate * BytesPerFrame * 15
            || capture.socket->write(bytes) != size) {
            qWarning() << "Dock video audio transport stalled" << capture.socket->bytesToWrite()
                       << capture.socket->errorString();
            status = E_FAIL;
            break;
        }
        if (SUCCEEDED(status))
            status = capture.packets->GetNextPacketSize(&frames);
    }
    if (FAILED(status)) {
        qWarning() << "Dock video process audio capture failed" << Qt::hex << status;
        capture.notifier->setEnabled(false);
        emit failed();
    }
}
