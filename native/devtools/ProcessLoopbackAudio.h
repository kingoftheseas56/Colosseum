#pragma once

#include <QObject>
#include <memory>

// Lives entirely on the recorder's audio thread.
class ProcessLoopbackAudio final : public QObject
{
    Q_OBJECT

public:
    static constexpr int SampleRate = 44100;
    static constexpr int Channels = 2;

    explicit ProcessLoopbackAudio(quint32 processId);
    ~ProcessLoopbackAudio() override;
    void initialize();

signals:
    void ready(const QString &pipe);
    void failed();

private:
    void start();
    void drain();

    struct Capture;
    std::unique_ptr<Capture> m_capture;
    const quint32 m_processId;
};
