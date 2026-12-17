#pragma once
#include <QObject>
#include <QVariantMap>
#include <QThreadPool>
#include <memory>

namespace alignment { struct SpineDocument; }
class LiveNarration final : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool available READ available CONSTANT)
    Q_PROPERTY(bool buffering READ buffering NOTIFY changed)
    Q_PROPERTY(int buffered READ buffered NOTIFY changed)
    Q_PROPERTY(int scanned READ scanned NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
    Q_PROPERTY(QString followState READ followState NOTIFY followStateChanged)
    Q_PROPERTY(QVariantMap preview READ preview NOTIFY previewChanged)
public:
    explicit LiveNarration(QObject *parent);
    ~LiveNarration() override;
    bool available() const;
    alignment::SpineDocument currentProse() const;
    bool buffering() const { return m_buffering; }
    int buffered() const { return m_ahead; }
    int scanned() const { return m_scanned; }
    QString error() const { return m_error; }
    QString followState() const { return m_follow ? "following" : "detached"; }
    QVariantMap preview() const { return m_preview; }
    Q_INVOKABLE void begin(QString book, QString epub, QString audio, int file, qint64 ms);
    Q_INVOKABLE bool hasSavedTiming(const QString &epub, const QString &audio) const;
    Q_INVOKABLE void prepareNext(QString audio);
    Q_INVOKABLE void stop();
    Q_INVOKABLE void setPlayhead(QString book, int file, qint64 ms);
    Q_INVOKABLE void detachFollow();
    Q_INVOKABLE void returnToNarration();
    Q_INVOKABLE void previewTime(QString book, int file, qint64 ms);
    Q_INVOKABLE void commitTime(QString book, int file, qint64 ms);
    Q_INVOKABLE void commitLocation(QString book, QVariantMap location);
signals:
    void changed();
    void holdForSeek();
    void readyAt(qint64 ms);
    void paintRequested(QVariantMap cue);
    void clearRequested();
    void navigationRequested(QVariantMap location);
    void audioSeekRequested(int chapter, qint64 timeMs, bool play);
    void followStateChanged();
    void previewChanged();
private:
    void pump();
    void paint();
    struct State;
    void schedule(const std::shared_ptr<State>& state, int start);
    std::shared_ptr<State> m_state;
    QThreadPool m_pool;
    QString m_error;
    QVariantMap m_preview;
    bool m_follow = true, m_buffering = false;
    int m_ahead = 0, m_scanned = 0;
};
