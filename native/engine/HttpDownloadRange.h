#pragma once

#include <QFile>
#include <QNetworkReply>
#include <QRegularExpression>

namespace HttpDownloadRange {

// Only a strong, single entity-tag can authorize an If-Range append.
// Reject control characters in persisted values before they reach a request.
inline QByteArray strongTag(const QByteArray &tag) {
    if (tag.size() < 2 || tag.size() > 1024 || tag.front() != '"' || tag.back() != '"')
        return {};
    for (qsizetype i = 1; i + 1 < tag.size(); ++i)
        if (tag[i] < 0x21 || tag[i] > 0x7e || tag[i] == '"') return {};
    return tag;
}

inline qint64 completeRangeLength(const QByteArray &header, qint64 expectedStart) {
    static const QRegularExpression contentRange(
        QStringLiteral("^bytes\\s+(\\d+)-(\\d+)/(\\d+)$"),
        QRegularExpression::CaseInsensitiveOption);
    const auto match = contentRange.match(QString::fromLatin1(header).trimmed());
    if (!match.hasMatch())
        return -1;
    bool startOk = false;
    bool endOk = false;
    bool totalOk = false;
    const qint64 start = match.captured(1).toLongLong(&startOk);
    const qint64 end = match.captured(2).toLongLong(&endOk);
    const qint64 total = match.captured(3).toLongLong(&totalOk);
    if (!startOk || !endOk || !totalOk || start != expectedStart || end < start
        || total <= end || end != total - 1)
        return -1;
    return total - start;
}

// Book and comic jobs retain their open file only within one mirror's
// retry budget. Their final archive and digest checks remain authoritative.
struct Attempt {
    QByteArray tag;
    QUrl resource;
    qint64 total = -1;
    qint64 offset = 0;
    bool checked = false;

    void prepare(QNetworkRequest& request, qint64 received) {
        request.setRawHeader("Accept-Encoding", "identity");
        checked = false;
        offset = received;
        if (offset > 0) {
            request.setRawHeader("Range", "bytes=" + QByteArray::number(offset) + "-");
            request.setRawHeader("If-Range", tag);
        }
    }

    bool canContinue(qint64 received) const {
        return !tag.isEmpty() && received > 0 && (total < 0 || received < total);
    }

    bool accept(QNetworkReply& reply, QFile& file, qint64& received) {
        if (checked) return true;
        const auto encoding = reply.rawHeader("Content-Encoding").trimmed().toLower();
        if (!encoding.isEmpty() && encoding != "identity") return false;
        bool ok = false;
        const auto length = reply.rawHeader("Content-Length").toLongLong(&ok);
        if (reply.hasRawHeader("Content-Length") && (!ok || length <= 0)) return false;
        const int status = reply.attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        if (status == 206) {
            const auto count = completeRangeLength(reply.rawHeader("Content-Range"), offset);
            if (offset <= 0 || count < 0 || (ok && length != count)
                || (total > 0 && total - offset != count) || resource != reply.url()
                || tag.isEmpty() || (reply.hasRawHeader("ETag") && reply.rawHeader("ETag") != tag))
                return false;
            total = offset + count;
        } else if (status == 200 && !reply.hasRawHeader("Content-Range")) {
            if (offset && (!file.resize(0) || !file.seek(0))) return false;
            received = offset = 0;
            resource = reply.url();
            tag = strongTag(reply.rawHeader("ETag"));
            total = ok ? length : -1;
        } else {
            return false;
        }
        checked = true;
        return true;
    }

    bool complete(qint64 received) const {
        return checked && received > 0 && (total < 0 || received == total);
    }
};

} // namespace HttpDownloadRange
