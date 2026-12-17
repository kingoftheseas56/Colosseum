#pragma once

#include "DownloadQueue.h"
#include <QElapsedTimer>
#include <QHash>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QPointer>
#include <QTimer>
#include <cstring>
#include <functional>
#include <utility>

// Application-thread budget. One job gets one share, even when it has
// several HTTP requests. Native torrents share one libtorrent session.
class DownloadBandwidth {
public:
    using Sink = std::function<void(int)>;
    static DownloadBandwidth &instance() {
        static DownloadBandwidth budget;
        return budget;
    }
    int limitKiB() const { return m_limit / 1024; }
    void setLimitKiB(int value) {
        m_limit = qBound(0, value, 1024 * 1024) * 1024;
        update();
    }
    void bindTorrentEngine(QObject *owner, Sink sink) {
        m_owner = owner;
        m_sink = std::move(sink);
        m_lastRate = -1;
        update();
    }
    void setTorrentJobs(int count) {
        m_torrents = count;
        update();
    }
    void join(const QString &group) { ++m_http[group]; update(); }
    void leave(const QString &group) {
        auto it = m_http.find(group);
        if (it != m_http.end() && !--it.value()) m_http.erase(it);
        update();
    }
    double rate(const QString &group) const {
        double rate = share();
        const auto ceiling = m_caps.value(group);
        if (ceiling && (!rate || rate > ceiling)) rate = ceiling;
        return rate / qMax(1, m_http.value(group));
    }
    void setGroupLimit(const QString &key, int bytes) {
        if (bytes > 0) m_caps.insert(key, bytes);
        else m_caps.remove(key);
    }
private:
    double share() const { return double(m_limit) / qMax<qsizetype>(1, m_http.size() + m_torrents); }
    void update() {
        // A zero limit means unlimited to libtorrent. When idle restore
        // the configured ceiling (also covers metadata and startup).
        const int rate = m_torrents ? int(share() * m_torrents) : m_limit;
        if (m_owner && m_sink && rate != m_lastRate) {
            m_lastRate = rate;
            m_sink(rate);
        }
    }
    QHash<QString, int> m_http, m_caps;
    int m_limit = 0;
    int m_torrents = 0;
    int m_lastRate = -1;
    QPointer<QObject> m_owner;
    Sink m_sink;
};

// Only wrap payload GETs. Limit Qt's network buffer as well as draining
// the reply, so a cap slows the sender instead of filling memory at line
// speed. Waiting for credit never blocks the GUI or the network thread.
class DownloadReply final : public QNetworkReply {
public:
    static QNetworkReply *get(QNetworkAccessManager *network, QNetworkRequest request,
                              const QString &group) {
        request.setAttribute(QNetworkRequest::AutoDeleteReplyOnFinishAttribute, false);
        // A full read buffer while intentionally paused is not a dead server.
        const int timeout = request.transferTimeout();
        if (timeout > 0) request.setTransferTimeout(0);
        auto *wire = network->get(request);
        auto *reply = new DownloadReply(network, wire, group);
        if (timeout > 0) reply->watch(timeout);
        return reply;
    }
    ~DownloadReply() override { release(); }
    void abort() override {
        if (isFinished()) return;
        setError(OperationCanceledError, tr("Download cancelled."));
        finish();
    }
    bool isSequential() const override { return true; }
    qint64 bytesAvailable() const override {
        return m_body.size() - m_pos + QNetworkReply::bytesAvailable();
    }
protected:
    qint64 readData(char *dst, qint64 size) override {
        const auto n = qMin(size, qint64(m_body.size() - m_pos));
        if (n <= 0) return isFinished() ? -1 : 0;
        std::memcpy(dst, m_body.constData() + m_pos, size_t(n));
        m_pos += n;
        if (m_pos == m_body.size()) { m_body.clear(); m_pos = 0; }
        return n;
    }
private:
    DownloadReply(QNetworkAccessManager *manager, QNetworkReply *wire, const QString &group)
        : QNetworkReply(manager), m_wire(wire), m_group(group) {
        setRequest(wire->request());
        setOperation(wire->operation());
        setUrl(wire->url());
        open(QIODevice::ReadOnly | QIODevice::Unbuffered);
        setProperty("downloadGroup", group);
        DownloadBandwidth::instance().join(group);
        m_clock.start();
        resizeBuffer();
        connect(wire, &QNetworkReply::redirected, this, &QNetworkReply::redirected);
        connect(wire, &QNetworkReply::metaDataChanged, this, [this] { metadata(); });
        connect(wire, &QNetworkReply::readyRead, this, [this] { drain(); });
        connect(wire, &QNetworkReply::finished, this, [this] { drain(); });
        if (wire->isFinished() || wire->bytesAvailable())
            QTimer::singleShot(0, this, [this] { drain(); });
    }
    void watch(int timeout) {
        auto *timer = new QTimer(this);
        timer->setInterval(timeout);
        connect(m_wire, &QNetworkReply::readyRead, timer, [timer] { timer->start(); });
        connect(m_wire, &QNetworkReply::metaDataChanged, timer, [timer] { timer->start(); });
        connect(timer, &QTimer::timeout, this, [this] {
            if (!m_wire || m_wire->bytesAvailable() || DownloadQueue::instance().stopped(m_group)) return;
            setError(TimeoutError, tr("The download timed out."));
            finish();
        });
        timer->start();
    }
    void metadata() {
        setUrl(m_wire->url());
        for (const auto attr : {QNetworkRequest::HttpStatusCodeAttribute,
                QNetworkRequest::HttpReasonPhraseAttribute, QNetworkRequest::RedirectionTargetAttribute})
            setAttribute(attr, m_wire->attribute(attr));
        for (const auto &header : m_wire->rawHeaderPairs()) setRawHeader(header.first, header.second);
        bool ok = false;
        const auto length = m_wire->rawHeader("Content-Length").toLongLong(&ok);
        m_total = ok ? length : -1;
    }
    void release() {
        if (!m_joined) return;
        m_joined = false;
        DownloadBandwidth::instance().leave(m_group);
        if (!m_wire) return;
        m_wire->disconnect(this);
        if (!m_wire->isFinished()) m_wire->abort();
        m_wire->deleteLater();
        m_wire = nullptr;
    }
    void finish() {
        setFinished(true);
        release();
        emit finished();
    }
    double resizeBuffer() {
        const double rate = DownloadBandwidth::instance().rate(m_group);
        const auto size = rate ? qBound(qint64(16384), qint64(rate / 12), qint64(1024 * 1024)) : 512 * 1024;
        if (size != m_wire->readBufferSize()) m_wire->setReadBufferSize(size);
        return rate;
    }
    void drain() {
        if (!m_wire || m_scheduled || isFinished()) return;
        if (DownloadQueue::instance().stopped(m_group)) {
            m_scheduled = true;
            QTimer::singleShot(200, this, [this] { m_scheduled = false; drain(); });
            return;
        }
        if (!m_received) metadata();
        const double rate = resizeBuffer();
        const auto elapsed = m_clock.nsecsElapsed();
        m_clock.restart();
        // A short burst absorbs timer jitter. Idle time cannot build up
        // seconds of credit. A mid-transfer change takes effect next tick.
        m_credit = qMin(rate * .1, m_credit + rate * (elapsed / 1e9));
        const auto available = m_wire->bytesAvailable();
        const auto count = rate ? qMin(available, qint64(m_credit)) : available;
        if (count > 0) {
            const auto bytes = m_wire->read(count);
            m_credit -= rate ? bytes.size() : 0;
            m_body += bytes;
            m_received += bytes.size();
            QPointer<DownloadReply> guard(this);
            emit readyRead();
            if (!guard || isFinished()) return;
            emit downloadProgress(m_received, m_total);
            if (!guard || isFinished()) return;
        }
        if (m_wire->bytesAvailable() > 0) {
            m_scheduled = true;
            QTimer::singleShot(20, Qt::PreciseTimer, this, [this] { m_scheduled = false; drain(); });
        } else if (m_wire->isFinished()) {
            if (m_wire->error() != NoError) setError(m_wire->error(), m_wire->errorString());
            finish();
        }
    }
    QPointer<QNetworkReply> m_wire;
    QString m_group;
    QElapsedTimer m_clock;
    double m_credit = 0;
    QByteArray m_body;
    qint64 m_received = 0, m_pos = 0, m_total = -1;
    bool m_scheduled = false, m_joined = true;
};
