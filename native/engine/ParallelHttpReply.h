#pragma once
#include "DownloadBandwidth.h"

#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QPointer>
#include <QTimer>
#include <algorithm>
#include <cstring>
#include <utility>

// Continue an already validated direct response as one sequential QIODevice.
// Each consumer drains readyRead synchronously into its own .part file, so
// cancellation, digest checks and restart only ever see a contiguous prefix.
namespace HttpDownloadRange {
class ParallelReply final : public QNetworkReply {
    static constexpr qint64 chunk = 4 * 1024 * 1024;
    static constexpr int width = 3;
    struct Segment {
        qint64 start, length;
        QPointer<QNetworkReply> reply;
        bool verified = false;
    };
public:
    static ParallelReply *takeOver(QObject *owner, QNetworkAccessManager *network,
                                   QNetworkReply *original, const QByteArray &strongTag,
                                   qint64 received, qint64 total) {
        if (!original || strongTag.isEmpty() || received <= 0 || total <= received || total - received < width * chunk
            || original->isFinished() || original->url() != original->request().url()
            || original->rawHeader("Accept-Ranges").trimmed().toLower() != "bytes")
            return nullptr;
        auto *next = new ParallelReply(owner, network, original->request(), strongTag, received, total);
        next->m_group = original->property("downloadGroup").toString();
        original->disconnect(owner);
        original->abort();
        original->deleteLater();
        return next;
    }
    ~ParallelReply() override { stop(); }
    void abort() override {
        if (!isFinished()) finish(OperationCanceledError);
    }
    qint64 bytesAvailable() const override {
        return pending.size() - cursor + QNetworkReply::bytesAvailable();
    }
    bool isSequential() const override { return true; }
protected:
    qint64 readData(char *dest, qint64 maxSize) override {
        const auto n = qMin(maxSize, qint64(pending.size() - cursor));
        if (n <= 0) return isFinished() ? -1 : 0;
        std::memcpy(dest, pending.constData() + cursor, size_t(n));
        cursor += n;
        return n;
    }
private:
    ParallelReply(QObject *owner, QNetworkAccessManager *manager, const QNetworkRequest &source,
                  const QByteArray &tag, qint64 received, qint64 size)
        : QNetworkReply(owner), network(manager), next(received), committed(received), total(size) {
        setRequest(source);
        setUrl(source.url());
        setOperation(QNetworkAccessManager::GetOperation);
        setAttribute(QNetworkRequest::HttpStatusCodeAttribute, 206);
        setRawHeader("ETag", tag);
        open(QIODevice::ReadOnly | QIODevice::Unbuffered);
        QTimer::singleShot(0, this, [this] { if (!isFinished()) fill(); });
    }

    void fill() {
        if (!network) { finish(UnknownNetworkError); return; }
        while (next < total && segments.size() < width) {
            const auto length = qMin(chunk, total - next);
            auto req = request();
            req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
            req.setAttribute(QNetworkRequest::AutoDeleteReplyOnFinishAttribute, false);
            req.setRawHeader("Range", "bytes=" + QByteArray::number(next) + "-"
                             + QByteArray::number(next + length - 1));
            req.setRawHeader("If-Range", rawHeader("ETag"));
            auto *part = DownloadReply::get(network, req, m_group);
            part->setReadBufferSize(length + 1);
            segments.append(Segment{next, length, part});
            connect(part, &QNetworkReply::readyRead, this, [this, part, length] {
                if (part->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt() != 206
                    || part->bytesAvailable() > length) {
                    reject(part);
                    return;
                }
                // Report network progress even when the first range is slow.
                // Only committed bytes are eligible for restart.
                qint64 received = committed;
                for (const auto &s : std::as_const(segments))
                    if (s.reply) received += s.reply->bytesAvailable();
                emit downloadProgress(qMin(received, total), total);
            });
            connect(part, &QNetworkReply::finished, this, [this, part] { accept(part); });
            next += length;
        }
    }
    void stop() {
        for (const auto &s : std::as_const(segments)) {
            if (!s.reply) continue;
            s.reply->disconnect(this);
            if (!s.reply->isFinished()) s.reply->abort();
            s.reply->deleteLater();
        }
        segments.clear();
    }
    void finish(NetworkError code) {
        setFinished(true);
        stop();
        if (code != NoError) setError(code, tr("Interrupted parallel download."));
        emit finished();
    }
    void reject(QNetworkReply *part) {
        const auto status = part->attribute(QNetworkRequest::HttpStatusCodeAttribute);
        setAttribute(QNetworkRequest::HttpStatusCodeAttribute, status);
        if (part->hasRawHeader("Retry-After")) setRawHeader("Retry-After", part->rawHeader("Retry-After"));
        if (part->hasRawHeader("ETag")) setRawHeader("ETag", part->rawHeader("ETag"));
        finish(TemporaryNetworkFailureError);
    }
    void accept(QNetworkReply *part) {
        auto it = std::find_if(segments.begin(), segments.end(),
                               [part](const Segment &s) { return s.reply == part; });
        if (it == segments.end() || it->verified) return;
        const auto range = "bytes " + QByteArray::number(it->start) + "-"
            + QByteArray::number(it->start + it->length - 1) + "/" + QByteArray::number(total);
        const auto encoding = part->rawHeader("Content-Encoding").trimmed().toLower();
        if (part->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt() != 206
            || part->error() != NoError || part->url() != url() || part->rawHeader("ETag") != rawHeader("ETag")
            || (!encoding.isEmpty() && encoding != "identity")
            || part->rawHeader("Content-Range").trimmed().toLower() != range
            || (part->hasRawHeader("Content-Length")
                && part->rawHeader("Content-Length").trimmed() != QByteArray::number(it->length))
            || part->bytesAvailable() != it->length) {
            reject(part);
            return;
        }
        it->verified = true;
        // Out-of-order segments stay in their bounded reply buffers.
        QPointer<ParallelReply> guard(this);
        while (!segments.isEmpty() && segments.first().verified) {
            const auto front = segments.takeFirst();
            pending = front.reply->readAll();
            cursor = 0;
            front.reply->deleteLater();
            if (front.start != committed || pending.size() != front.length) {
                finish(TemporaryNetworkFailureError);
                return;
            }
            emit readyRead();
            if (!guard || isFinished()) return;
            if (bytesAvailable()) { finish(UnknownNetworkError); return; }
            pending.clear();
            cursor = 0;
            committed += front.length;
        }
        if (committed == total) finish(NoError);
        else fill();
    }
    QString m_group;
    QPointer<QNetworkAccessManager> network;
    QList<Segment> segments;
    QByteArray pending;
    qint64 cursor = 0;
    qint64 next, committed, total;
};
} // namespace HttpDownloadRange
