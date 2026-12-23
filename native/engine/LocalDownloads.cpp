#include "LocalDownloads.h"
#include "DownloadQueue.h"
#include "DownloadBandwidth.h"
#include <QSettings>

#include "LocalDownloadsProjection.h"
#include "DownloadMediaPaths.h"
#include "MangaDownloader.h"
#include "BookDownloader.h"
#include "BookFormat.h"
#include "ComicCoverId.h"
#include <QFileInfo>
#include "ComicDownloader.h"
#include "MangaTankobanService.h"
#include "../player/downloadstore.h"
#include "../account/DownloadIntentStore.h"

#include <QMetaObject>
#include <QDebug>
#include <QRegularExpression>
#include <QSet>
#include <QTimer>

namespace {
QString seriesKeyForEpisodeShow(const QString &seriesTitle) {
    return QStringLiteral("show:") + seriesTitle.toLower().simplified();
}

QString boundedError(const QString &reason) {
    QString out = reason;
    out.remove(QChar::Null);
    out.replace(QRegularExpression(QStringLiteral("[\\x00-\\x08\\x0b\\x0c\\x0e-\\x1f]")),
                QStringLiteral(" "));
    return out.simplified().left(240);
}

QVariantList invokeList(QObject *object, const char *method) {
    if (!object)
        return {};
    QVariantList result;
    if (!QMetaObject::invokeMethod(object, method, Qt::DirectConnection,
                                   Q_RETURN_ARG(QVariantList, result))) {
        return {};
    }
    return result;
}

QString failureTitleFallback(const QString &world, const QString &id) {
    static const QRegularExpression volumeId(
        QStringLiteral("^tankoban:[^:]+:volume:([^:]+)$"),
        QRegularExpression::CaseInsensitiveOption);
    const QRegularExpressionMatch match = volumeId.match(id);
    if (match.hasMatch())
        return QStringLiteral("Vol. ") + match.captured(1);

    if (world == QStringLiteral("tankoban")
        && id.startsWith(QStringLiteral("tankoyomi:"), Qt::CaseInsensitive)) {
        return LocalDownloadsProjection::chapterLabel(id, QString());
    }

    // A routing-shaped id is an implementation detail, never a humane title.
    if (world == QStringLiteral("tankoban")
            && (id.contains(QStringLiteral("tankoban:"), Qt::CaseInsensitive)
                || id.contains(QStringLiteral(":volume:"), Qt::CaseInsensitive))) {
        return QStringLiteral("Tankoban volume");
    }
    return id;
}
} // namespace

LocalDownloads::LocalDownloads(MangaDownloader *manga, BookDownloader *books,
                               ComicDownloader *comics, DownloadStore *videos,
                               MangaTankobanService *volumes, QObject *parent)
    : QObject(parent), m_manga(manga), m_books(books), m_comics(comics), m_videos(videos),
      m_volumes(volumes) {
    initialize();
}

LocalDownloads::LocalDownloads(MangaDownloader *manga, BookDownloader *books,
                               ComicDownloader *comics, DownloadStore *videos,
                               QObject *volumeSource, QObject *parent)
    : QObject(parent), m_manga(manga), m_books(books), m_comics(comics), m_videos(videos),
      m_volumeSource(volumeSource) {
    initialize();
}

QVariantList LocalDownloads::transferQueue() const {
    auto rows = DownloadQueue::instance().snapshot();
    rows.removeIf([](const QVariant &v) { return v.toMap().value("key").toString().isEmpty(); });
    return rows;
}
int LocalDownloads::transferLimit() const { return DownloadQueue::instance().limit(); }
void LocalDownloads::setTransferLimit(int limit) {
    DownloadQueue::instance().setLimit(limit);
    QSettings().setValue("downloads/transferLimit", transferLimit());
}
bool LocalDownloads::queueSuspended() const { return DownloadQueue::instance().suspended(); }
void LocalDownloads::suspendQueue(bool suspended) { DownloadQueue::instance().setSuspended(suspended); }
bool LocalDownloads::prioritizeTransfer(const QString &key) { return !key.isEmpty() && DownloadQueue::instance().prioritize(key); }
bool LocalDownloads::holdTransfer(const QString &key, bool held) { return !key.isEmpty() && DownloadQueue::instance().hold(key, held); }

int LocalDownloads::downloadLimitKiB() const { return DownloadBandwidth::instance().limitKiB(); }
void LocalDownloads::setDownloadLimitKiB(int value) {
    if (value == downloadLimitKiB()) return;
    DownloadBandwidth::instance().setLimitKiB(value);
    QSettings().setValue("downloads/limitKiB", downloadLimitKiB());
    emit downloadLimitChanged();
}

void LocalDownloads::initialize() {
    DownloadBandwidth::instance().setLimitKiB(QSettings().value("downloads/limitKiB", 0).toInt());
    auto &queue = DownloadQueue::instance();
    queue.observe(this, [this] {
        DownloadBandwidth::instance().setTorrentJobs(DownloadQueue::instance().torrentJobs());
        armRevision();
    });
    queue.setLimit(QSettings().value("downloads/transferLimit", 3).toInt());
    // Every backend mutation bumps the revision; progress signals are chatty
    // (per page / per chunk), so bumps coalesce through a 400 ms timer.
    m_coalesce = new QTimer(this);
    m_coalesce->setSingleShot(true);
    m_coalesce->setInterval(400);
    connect(m_coalesce, &QTimer::timeout, this, [this]() {
        ++m_revision;
        emit changed();
    });
    auto arm = [this]() { armRevision(); };

    if (m_manga) {
        connect(m_manga, &MangaDownloader::progress, this,
                [this, arm](const QString &id, int, int) {
                    clearFailure(QStringLiteral("tankoban"), id); arm();
                });
        connect(m_manga, &MangaDownloader::finished, this,
                [this, arm](const QString &id) {
                    clearFailure(QStringLiteral("tankoban"), id); arm();
                });
        connect(m_manga, &MangaDownloader::failed, this,
                [this, arm](const QString &id, const QString &reason) {
                    rememberFailure(QStringLiteral("tankoban"), id, reason); arm();
                });
        connect(m_manga, &MangaDownloader::removed, this,
                [this, arm](const QString &id) {
                    clearFailure(QStringLiteral("tankoban"), id); arm();
                });
    }
    if (m_books) {
        connect(m_books, &BookDownloader::resolving, this, arm);
        connect(m_books, &BookDownloader::progress, this,
                [this, arm](const QString &id, double, double) {
                    clearFailure(QStringLiteral("biblio"), id); arm();
                });
        connect(m_books, &BookDownloader::finished, this,
                [this, arm](const QString &id, const QString &) {
                    clearFailure(QStringLiteral("biblio"), id); arm();
                });
        connect(m_books, &BookDownloader::failed, this,
                [this, arm](const QString &id, const QString &reason) {
                    rememberFailure(QStringLiteral("biblio"), id, reason); arm();
                });
        connect(m_books, &BookDownloader::removed, this,
                [this, arm](const QString &id) {
                    clearFailure(QStringLiteral("biblio"), id); arm();
                });
    }
    if (m_comics) {
        connect(m_comics, &ComicDownloader::progress, this,
                [this, arm](const QString &id, double, double) {
                    clearFailure(QStringLiteral("tankoban"), id); arm();
                });
        connect(m_comics, &ComicDownloader::finished, this,
                [this, arm](const QString &id) {
                    clearFailure(QStringLiteral("tankoban"), id); arm();
                });
        connect(m_comics, &ComicDownloader::failed, this,
                [this, arm](const QString &id, const QString &reason) {
                    rememberFailure(QStringLiteral("tankoban"), id, reason); arm();
                });
        connect(m_comics, &ComicDownloader::removed, this,
                [this, arm](const QString &id) {
                    clearFailure(QStringLiteral("tankoban"), id); arm();
                });
    }
    if (m_videos) {
        connect(m_videos, &DownloadStore::changed, this, arm);
        connect(m_videos, &DownloadStore::libraryChanged, this, arm);
    }
    if (m_volumes) {
        connect(m_volumes, &MangaTankobanService::recoveryReadyChanged, this, arm);
        connect(m_volumes, &MangaTankobanService::progress, this,
                [this, arm](const QString &id, double, double) {
                    clearFailure(QStringLiteral("tankoban"), id); arm();
                });
        connect(m_volumes, &MangaTankobanService::finished, this,
                [this, arm](const QString &id) {
                    clearFailure(QStringLiteral("tankoban"), id); arm();
                });
        connect(m_volumes, &MangaTankobanService::failed, this,
                [this, arm](const QString &id, const QString &reason) {
                    rememberFailure(QStringLiteral("tankoban"), id, reason); arm();
                });
        connect(m_volumes, &MangaTankobanService::removed, this,
                [this, arm](const QString &id) {
                     clearFailure(QStringLiteral("tankoban"), id); arm();
                 });
    }
    if (m_volumeSource) {
        connect(m_volumeSource, SIGNAL(failed(QString,QString)),
                this, SLOT(onTestVolumeFailed(QString,QString)));
    }
}

void LocalDownloads::armRevision() {
    if (m_coalesce && !m_coalesce->isActive())
        m_coalesce->start();
}

void LocalDownloads::setDownloadIntentStore(DownloadIntentStore *store) {
    m_downloadIntents = store;
}

QVariantList LocalDownloads::portableDownloadIntents() const {
    QVariantList result;
    for (const QString &world : {QStringLiteral("tankoban"),
                                 QStringLiteral("biblio"),
                                 QStringLiteral("theatre")}) {
        const QVariantList rows = itemsForWorld(world);
        for (const QVariant &value : rows) {
            const QVariantMap row = value.toMap();
            if (row.value(QStringLiteral("id")).toString().trimmed().isEmpty())
                continue;
            QVariantMap intent;
            for (const QString &field : {
                     QStringLiteral("id"), QStringLiteral("world"),
                     QStringLiteral("kind"), QStringLiteral("itemKind"),
                     QStringLiteral("title"),
                     QStringLiteral("subtitle"), QStringLiteral("seriesTitle"),
                     QStringLiteral("season"), QStringLiteral("episode"),
                     QStringLiteral("seriesId"), QStringLiteral("label"),
                     QStringLiteral("author")}) {
                if (row.contains(field))
                    intent.insert(field, row.value(field));
            }
            intent.insert(QStringLiteral("world"), world);
            result.append(intent);
        }
    }
    return result;
}

QVariantList LocalDownloads::availableElsewhere() const {
    if (!m_downloadIntents)
        return {};

    QSet<QString> localKeys;
    for (const QString &world : {QStringLiteral("tankoban"),
                                 QStringLiteral("biblio"),
                                 QStringLiteral("theatre")}) {
        for (const QVariant &value : itemsForWorld(world)) {
            const QVariantMap row = value.toMap();
            if (row.value(QStringLiteral("missing")).toBool())
                continue;
            localKeys.insert(world + QLatin1Char('/')
                             + row.value(QStringLiteral("id")).toString());
        }
    }

    QVariantList result;
    for (const QVariant &value : m_downloadIntents->records()) {
        QVariantMap row = value.toMap();
        const QString key = row.value(QStringLiteral("world")).toString()
            + QLatin1Char('/') + row.value(QStringLiteral("id")).toString();
        if (localKeys.contains(key))
            continue;
        row.insert(QStringLiteral("availableElsewhere"), true);
        row.insert(QStringLiteral("missing"), true);
        row.insert(QStringLiteral("canRedownload"),
                   LocalDownloadsProjection::canRedownload(row));
        result.append(row);
    }
    return result;
}

QVariantMap LocalDownloads::redownload(const QVariantMap &item) {
    const QString world = item.value(QStringLiteral("world")).toString();
    const QString id = item.value(QStringLiteral("id")).toString();
    if (id.isEmpty())
        return {{QStringLiteral("success"), false},
                {QStringLiteral("message"), QStringLiteral("This download has no usable identity.")}};

    const auto rememberIntent = [this, &item]() -> QVariantMap {
        if (!m_downloadIntents || !m_downloadIntents->active())
            return {};
        QString error;
        if (m_downloadIntents->remember(item, &error))
            return {};
        return {
            {QStringLiteral("success"), false},
            {QStringLiteral("message"),
             error.isEmpty()
                 ? QStringLiteral("The download intent could not be saved.")
                 : error}
        };
    };

    if (world == QStringLiteral("theatre") && m_videos) {
        const QVariantMap intentError = rememberIntent();
        if (!intentError.isEmpty())
            return intentError;
        for (const QVariant &value : m_videos->downloadedVideos()) {
            const QVariantMap row = value.toMap();
            if (row.value(QStringLiteral("id")).toString() == id
                && row.value(QStringLiteral("missing")).toBool()) {
                const QVariantMap removed = m_videos->removeVideo(id);
                if (removed.value(QStringLiteral("success")).toBool() == false)
                    return removed;
                break;
            }
        }
        QVariantMap request = item;
        request.remove(QStringLiteral("availableElsewhere"));
        request.remove(QStringLiteral("missing"));
        request.remove(QStringLiteral("canRedownload"));
        m_videos->enqueue(request);
        bump();
        return {{QStringLiteral("success"), true}};
    }

    if (world == QStringLiteral("biblio") && m_books) {
        const QFileInfo previous(item.value(QStringLiteral("path")).toString());
        if (!previous.suffix().isEmpty() && !BookFormat::supported(previous.suffix())) {
            return {{QStringLiteral("success"), false},
                    {QStringLiteral("message"), tr("This edition cannot be opened on this device. Choose an EPUB edition.")}};
        }
        const QVariantMap intentError = rememberIntent();
        if (!intentError.isEmpty())
            return intentError;
        if (m_bookTorrents && id.size() == 40) {
            const QString title = item.value(QStringLiteral("title")).toString();
            const QString author = item.value(QStringLiteral("author")).toString();
            QMetaObject::invokeMethod(m_bookTorrents, "download", Qt::DirectConnection,
                                      Q_ARG(QString, id), Q_ARG(QString, title), Q_ARG(QString, author));
            bump();
            return {{QStringLiteral("success"), true}};
        }
        m_books->downloadBook(
            id,
            previous.suffix().isEmpty() ? QString() : previous.fileName(),
            item.value(QStringLiteral("title")).toString(),
            0,
            item.value(QStringLiteral("author")).toString());
        bump();
        return {{QStringLiteral("success"), true}};
    }

    if (world == QStringLiteral("tankoban")
        && LocalDownloadsProjection::itemKind(item) == QStringLiteral("chapter")
        && m_manga) {
        if (DownloadMediaPaths::moving() || !DownloadMediaPaths::ready())
            return {{QStringLiteral("success"), false},
                    {QStringLiteral("message"), tr("The download location is unavailable. Try again when it is ready.")}};
        const QVariantMap intentError = rememberIntent();
        if (!intentError.isEmpty())
            return intentError;
        m_manga->downloadChapter(
            id,
            item.value(QStringLiteral("seriesId")).toString(),
            item.value(QStringLiteral("seriesTitle")).toString(),
            item.value(QStringLiteral("label")).toString());
        bump();
        return {{QStringLiteral("success"), true}};
    }

    return {{QStringLiteral("success"), false},
            {QStringLiteral("message"), QStringLiteral("This item needs its original source selected again on this device.")}};
}

void LocalDownloads::onTestVolumeFailed(const QString &id, const QString &reason) {
    rememberFailure(QStringLiteral("tankoban"), id, reason);
    armRevision();
}

void LocalDownloads::bump() {
    ++m_revision;
    emit changed();
}

QString LocalDownloads::failureKey(const QString &world, const QString &id) {
    return world + QLatin1Char(':') + id;
}

void LocalDownloads::rememberFailure(const QString &world, const QString &id,
                                     const QString &reason) {
    QVariantMap row;
    const QVariantList current = activeJobs();
    for (const QVariant &value : current) {
        const QVariantMap candidate = value.toMap();
        if (candidate.value(QStringLiteral("world")).toString() == world
                && candidate.value(QStringLiteral("id")).toString() == id) {
            // MangaTankobanService keeps the failed acquisition in m_acq long
            // enough for this signal. Its failed-state row is therefore the
            // authoritative title source; excluding it loses the human label
            // and falls through to the internal routing id.
            row = candidate;
            break;
        }
    }
    row.insert(QStringLiteral("world"), world);
    row.insert(QStringLiteral("id"), id);
    row.insert(QStringLiteral("itemKind"),
               LocalDownloadsProjection::itemKind(row));
    if (row.value(QStringLiteral("title")).toString().isEmpty())
        row.insert(QStringLiteral("title"), failureTitleFallback(world, id));
    row.insert(QStringLiteral("state"), QStringLiteral("failed"));
    row.insert(QStringLiteral("error"), boundedError(reason));
    row.insert(QStringLiteral("canPlay"), false);
    row.insert(QStringLiteral("canRetry"), false);
    row.insert(QStringLiteral("canPause"), false);
    row.insert(QStringLiteral("canResume"), false);
    row.insert(QStringLiteral("canCancel"), false);
    row.insert(QStringLiteral("canDismiss"), true);
    m_failures.insert(failureKey(world, id), row);
}

void LocalDownloads::clearFailure(const QString &world, const QString &id) {
    m_failures.remove(failureKey(world, id));
}

void LocalDownloads::dismissFailure(const QString &world, const QString &id) {
    // Failed videos stay in their own queue so they can be retried.
    if (world == QStringLiteral("theatre")) {
        const QVariantList jobs = m_videos ? m_videos->jobs() : QVariantList();
        for (const QVariant &value : jobs) {
            const QVariantMap job = value.toMap();
            if (job.value(QStringLiteral("id")).toString() == id
                    && job.value(QStringLiteral("state")).toString() == QStringLiteral("failed")) {
                cancel(world, id);
                return;
            }
        }
        return;
    }
    if (m_failures.remove(failureKey(world, id)))
        bump();
}

// ── item normalization: every backend row becomes the same shape ──
// { id, world, kind, seriesKey, seriesTitle, title, subtitle, bytes, addedAt,
//   missing, pages?, path?, season?, episode? }

QVariantList LocalDownloads::tankobanItems() const {
    QVariantList out;
    if (m_manga) {
        const QVariantList chapters = m_manga->downloadedChapters();
        for (const QVariant &v : chapters) {
            QVariantMap e = v.toMap();
            e.insert(QStringLiteral("world"), QStringLiteral("tankoban"));
            e.insert(QStringLiteral("kind"), QStringLiteral("manga"));
            e.insert(QStringLiteral("itemKind"), QStringLiteral("chapter"));
            e.insert(QStringLiteral("seriesKey"),
                     QStringLiteral("manga:") + e.value(QStringLiteral("seriesId")).toString());
            const QString label = LocalDownloadsProjection::chapterLabel(
                e.value(QStringLiteral("id")).toString(),
                e.value(QStringLiteral("label")).toString());
            e.insert(QStringLiteral("label"), label);
            e.insert(QStringLiteral("title"), label);
            e.insert(QStringLiteral("subtitle"),
                     QStringLiteral("%1 pages · chapter").arg(e.value(QStringLiteral("pages")).toInt()));
            out.append(e);
        }
    }
    if (m_comics) {
        const QVariantList issues = m_comics->downloadedIssues();
        for (const QVariant &v : issues) {
            QVariantMap e = v.toMap();
            e.insert(QStringLiteral("world"), QStringLiteral("tankoban"));
            e.insert(QStringLiteral("kind"), QStringLiteral("comic"));
            e.insert(QStringLiteral("itemKind"), QStringLiteral("issue"));
            e.insert(QStringLiteral("seriesKey"),
                     QStringLiteral("comic:") + e.value(QStringLiteral("seriesId")).toString());
            e.insert(QStringLiteral("title"), e.value(QStringLiteral("label")).toString());
            e.insert(QStringLiteral("subtitle"),
                     QStringLiteral("%1 pages · western").arg(e.value(QStringLiteral("pages")).toInt()));
            out.append(e);
        }
    }
    // Tankoban volume mode: whole manga volumes ingested by MangaTankobanService.
    // Same series bucket as the series' chapters ("manga:<seriesId>") so a series
    // downloaded both ways stays ONE card.
    if (m_volumes) {
        const QVariantList vols = m_volumes->downloadedVolumes();
        for (const QVariant &v : vols) {
            QVariantMap e = v.toMap();
            e.insert(QStringLiteral("world"), QStringLiteral("tankoban"));
            e.insert(QStringLiteral("kind"), QStringLiteral("manga"));
            e.insert(QStringLiteral("itemKind"), QStringLiteral("volume"));
            e.insert(QStringLiteral("seriesKey"),
                     QStringLiteral("manga:") + e.value(QStringLiteral("seriesId")).toString());
            e.insert(QStringLiteral("title"), e.value(QStringLiteral("label")).toString());
            e.insert(QStringLiteral("subtitle"),
                     QStringLiteral("%1 pages · volume").arg(e.value(QStringLiteral("pages")).toInt()));
            out.append(e);
        }
    }
    return out;
}

QVariantList LocalDownloads::biblioItems() const {
    QVariantList out;
    QVariantList books = m_books ? m_books->downloadedBooks() : QVariantList{};
    books.append(invokeList(m_bookTorrents, "downloadedBooks"));
    for (const QVariant &v : books) {
        QVariantMap e = v.toMap();
        e.insert(QStringLiteral("world"), QStringLiteral("biblio"));
        e.insert(QStringLiteral("kind"), QStringLiteral("book"));
        e.insert(QStringLiteral("itemKind"), QStringLiteral("edition"));
        // Cluster by author when the engine knows one (new entries persist it);
        // otherwise each book stands as its own card. Honest, never guessed.
        const QString author = e.value(QStringLiteral("author")).toString();
        if (!author.isEmpty()) {
            e.insert(QStringLiteral("seriesKey"),
                     QStringLiteral("author:") + author.toLower().simplified());
            e.insert(QStringLiteral("seriesTitle"), author);
        } else {
            e.insert(QStringLiteral("seriesKey"),
                     QStringLiteral("book:") + e.value(QStringLiteral("id")).toString());
            e.insert(QStringLiteral("seriesTitle"), e.value(QStringLiteral("title")).toString());
        }
        const QString path = e.value(QStringLiteral("path")).toString();
        const QString ext = path.section(QLatin1Char('.'), -1).toUpper();
        if (ext == QStringLiteral("EPUB") && !e.value(QStringLiteral("missing")).toBool()) {
            const QString local = QStringLiteral("image://vaultbookcover/")
                + Colosseum::buildComicCoverId(path, QStringLiteral("@opf"));
            e.insert(QStringLiteral("localArt"), local);
            if (e.value(QStringLiteral("art")).toString().isEmpty()) e.insert(QStringLiteral("art"), local);
        }
        e.insert(QStringLiteral("subtitle"), ext.size() <= 5 ? ext : QString());
        out.append(e);
    }
    return out;
}

// Presentation only. Keep device paths out of synced progress and match by
// exact edition or chapter/volume identity, never by title or author.
QVariantMap LocalDownloads::readingArtwork(const QString &kind) const {
    QVariantMap result;
    if (kind != QStringLiteral("book") && kind != QStringLiteral("manga")) return result;
    const auto rows = kind == QStringLiteral("book") ? biblioItems() : tankobanItems();
    for (const auto &value : rows) {
        const auto row = value.toMap();
        if (row.value(QStringLiteral("kind")) != kind || row.value(QStringLiteral("missing")).toBool()) continue;
        const QString id = row.value(QStringLiteral("id")).toString();
        const QString art = row.value(QStringLiteral("art")).toString();
        if (id.isEmpty() || art.isEmpty()) continue;
        const QVariantMap images{{QStringLiteral("cover"), art},
                                 {QStringLiteral("localArt"), row.value(QStringLiteral("localArt"))}};
        result.insert(id, images);
        const QString series = row.value(QStringLiteral("seriesId")).toString();
        if (!series.isEmpty() && !result.contains(series)) result.insert(series, images);
    }
    return result;
}

QVariantList LocalDownloads::theatreItems() const {
    QVariantList out;
    if (!m_videos)
        return out;
    const QVariantList vids = m_videos->downloadedVideos();
    for (const QVariant &v : vids) {
        QVariantMap e = v.toMap();
        e.insert(QStringLiteral("world"), QStringLiteral("theatre"));
        const bool episode = e.value(QStringLiteral("kind")).toString() == QStringLiteral("episode");
        e.insert(QStringLiteral("itemKind"),
                 episode ? QStringLiteral("episode") : QStringLiteral("film"));
        const QString seriesTitle = e.value(QStringLiteral("seriesTitle")).toString();
        e.insert(QStringLiteral("seriesKey"),
                 episode && !seriesTitle.isEmpty()
                     ? seriesKeyForEpisodeShow(seriesTitle)
                     : QStringLiteral("movie:") + e.value(QStringLiteral("id")).toString());
        if (!episode)
            e.insert(QStringLiteral("seriesTitle"), e.value(QStringLiteral("title")).toString());
        if (episode) {
            const int s = e.value(QStringLiteral("season")).toInt();
            const int ep = e.value(QStringLiteral("episode")).toInt();
            if (s > 0 || ep > 0)
                e.insert(QStringLiteral("subtitle"),
                         QStringLiteral("S%1E%2").arg(s, 2, 10, QLatin1Char('0')).arg(ep, 2, 10, QLatin1Char('0')));
        }
        out.append(e);
    }
    return out;
}

QVariantList LocalDownloads::itemsForWorld(const QString &world) const {
    if (world == QStringLiteral("tankoban")) return tankobanItems();
    if (world == QStringLiteral("biblio")) return biblioItems();
    if (world == QStringLiteral("theatre")) return theatreItems();
    return {};
}

QVariantList LocalDownloads::series(const QString &world) const {
    return LocalDownloadsProjection::aggregateSeries(itemsForWorld(world), world);
}

QVariantList LocalDownloads::items(const QString &world, const QString &seriesKey) const {
    QVariantList out;
    const QVariantList all = itemsForWorld(world);
    for (const QVariant &v : all) {
        QVariantMap row = v.toMap();
        if (row.value(QStringLiteral("seriesKey")).toString() != seriesKey)
            continue;
        row.insert(QStringLiteral("canRedownload"), LocalDownloadsProjection::canRedownload(row));
        out.append(row);
    }
    std::sort(out.begin(), out.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value(QStringLiteral("addedAt")).toDouble()
             > b.toMap().value(QStringLiteral("addedAt")).toDouble();
    });
    return out;
}

QVariantList LocalDownloads::activeJobs() const {
    QVariantList out;
    if (m_manga) {
        const QVariantList jobs = m_manga->activeChapterJobs();
        for (const QVariant &v : jobs) {
            QVariantMap j = v.toMap();
            const QString chapterId = j.value(QStringLiteral("id")).toString();
            const QString seriesTitle = j.value(QStringLiteral("seriesTitle")).toString();
            const QString label = LocalDownloadsProjection::chapterLabel(
                chapterId, j.value(QStringLiteral("label")).toString());
            const QString title = seriesTitle.isEmpty()
                ? label : QStringLiteral("%1 — %2").arg(seriesTitle, label);
            const int done = j.value(QStringLiteral("done")).toInt();
            const int total = j.value(QStringLiteral("total")).toInt();
            out.append(QVariantMap{
                {QStringLiteral("world"), QStringLiteral("tankoban")},
                {QStringLiteral("id"), chapterId},
                {QStringLiteral("seriesId"), j.value(QStringLiteral("seriesId"))},
                {QStringLiteral("seriesTitle"), seriesTitle},
                {QStringLiteral("label"), label},
                {QStringLiteral("kind"), QStringLiteral("manga")},
                {QStringLiteral("itemKind"), QStringLiteral("chapter")},
                {QStringLiteral("title"), title},
                {QStringLiteral("state"), j.value(QStringLiteral("state"))},
                {QStringLiteral("ratio"), total > 0 ? double(done) / double(total) : 0.0},
                {QStringLiteral("detail"), total > 0
                    ? QStringLiteral("%1 of %2 pages").arg(done).arg(total) : QString()}
            });
        }
    }
    if (m_volumes || m_volumeSource) {
        const QVariantList jobs = m_volumes
            ? m_volumes->activeVolumeJobs()
            : invokeList(m_volumeSource, "activeVolumeJobs");
        for (const QVariant &v : jobs) {
            QVariantMap j = v.toMap();
            const double done = j.value(QStringLiteral("done")).toDouble();
            const double total = j.value(QStringLiteral("total")).toDouble();
            const QString title = j.contains(QStringLiteral("title"))
                ? j.value(QStringLiteral("title")).toString()
                : QStringLiteral("%1 — %2")
                    .arg(j.value(QStringLiteral("seriesTitle")).toString(),
                         j.value(QStringLiteral("label")).toString());
            out.append(QVariantMap{
                {QStringLiteral("world"), QStringLiteral("tankoban")},
                {QStringLiteral("id"), j.value(QStringLiteral("id"))},
                {QStringLiteral("seriesTitle"), j.value(QStringLiteral("seriesTitle"))},
                {QStringLiteral("label"), j.value(QStringLiteral("label"))},
                {QStringLiteral("kind"), QStringLiteral("manga")},
                {QStringLiteral("itemKind"), QStringLiteral("volume")},
                {QStringLiteral("title"), title},
                {QStringLiteral("state"), j.value(QStringLiteral("state"))},
                {QStringLiteral("ratio"), total > 0 ? done / total : 0.0},
                // received/total (bytes): the Downloads page's group progress bar
                // (DownloadsPage.qml, hasKnownTotal) sums these across a group's rows — without
                // them a grouped batch renders with a correct title but no bar and "0 of N
                // landed" against real work in flight (2026-08-05 grouping design).
                {QStringLiteral("received"), done},
                {QStringLiteral("total"), total},
                {QStringLiteral("groupKey"), j.value(QStringLiteral("groupKey"))},
                {QStringLiteral("groupUnit"), j.value(QStringLiteral("groupUnit"))},
                {QStringLiteral("badge"), j.value(QStringLiteral("badge"))},
                {QStringLiteral("detail"), total > 0
                    ? QStringLiteral("%1 of %2 MB").arg(done / 1048576.0, 0, 'f', 0)
                                                   .arg(total / 1048576.0, 0, 'f', 0)
                    : QString()}
            });
        }
    }
    if (m_comics) {
        const QVariantList jobs = m_comics->activeIssueJobs();
        for (const QVariant &v : jobs) {
            QVariantMap j = v.toMap();
            const double done = j.value(QStringLiteral("done")).toDouble();
            const double total = j.value(QStringLiteral("total")).toDouble();
            out.append(QVariantMap{
                {QStringLiteral("world"), QStringLiteral("tankoban")},
                {QStringLiteral("id"), j.value(QStringLiteral("id"))},
                {QStringLiteral("seriesTitle"), j.value(QStringLiteral("seriesTitle"))},
                {QStringLiteral("label"), j.value(QStringLiteral("label"))},
                {QStringLiteral("kind"), QStringLiteral("comic")},
                {QStringLiteral("itemKind"), QStringLiteral("issue")},
                {QStringLiteral("title"), QStringLiteral("%1 — %2")
                    .arg(j.value(QStringLiteral("seriesTitle")).toString(),
                         j.value(QStringLiteral("label")).toString())},
                {QStringLiteral("state"), j.value(QStringLiteral("state"))},
                {QStringLiteral("ratio"), total > 0 ? done / total : 0.0},
                {QStringLiteral("received"), done},
                {QStringLiteral("total"), total},
                {QStringLiteral("groupKey"), j.value(QStringLiteral("groupKey"))},
                {QStringLiteral("groupUnit"), j.value(QStringLiteral("groupUnit"))},
                {QStringLiteral("detail"), total > 0
                    ? QStringLiteral("%1 of %2 MB").arg(done / 1048576.0, 0, 'f', 0)
                                                   .arg(total / 1048576.0, 0, 'f', 0)
                    : QString()}
            });
        }
    }
    if (m_books || m_bookTorrents) {
        QVariantList jobs = m_books ? m_books->activeBookJobs() : QVariantList{};
        jobs.append(invokeList(m_bookTorrents, "activeBookJobs"));
        for (const QVariant &v : jobs) {
            QVariantMap j = v.toMap();
            const double done = j.value(QStringLiteral("done")).toDouble();
            const double total = j.value(QStringLiteral("total")).toDouble();
            out.append(QVariantMap{
                {QStringLiteral("world"), QStringLiteral("biblio")},
                {QStringLiteral("id"), j.value(QStringLiteral("id"))},
                {QStringLiteral("kind"), QStringLiteral("book")},
                {QStringLiteral("itemKind"), QStringLiteral("edition")},
                {QStringLiteral("editionTransport"), j.value(QStringLiteral("editionTransport"))},
                {QStringLiteral("art"), j.value(QStringLiteral("art"))},
                {"received", done}, {"total", total},
                {QStringLiteral("title"), j.value(QStringLiteral("title"))},
                {QStringLiteral("state"), j.value(QStringLiteral("state"))},
                {QStringLiteral("error"), j.value(QStringLiteral("error"))},
                {QStringLiteral("ratio"), total > 0 ? done / total : 0.0},
                {QStringLiteral("detail"), total > 0
                    ? QStringLiteral("%1 of %2 MB").arg(done / 1048576.0, 0, 'f', 1)
                                                   .arg(total / 1048576.0, 0, 'f', 1)
                    : QString()}
            });
        }
    }
    if (m_videos) {
        const QVariantList vjobs = m_videos->jobs();
        for (const QVariant &v : vjobs) {
            QVariantMap j = v.toMap();
            const double received = j.value(QStringLiteral("received")).toDouble();
            const double total = j.value(QStringLiteral("total")).toDouble();
            out.append(QVariantMap{
                {QStringLiteral("world"), QStringLiteral("theatre")},
                {QStringLiteral("id"), j.value(QStringLiteral("id"))},
                {QStringLiteral("groupKey"), j.value(QStringLiteral("groupKey"))},
                {QStringLiteral("kind"), j.value(QStringLiteral("kind"))},
                {QStringLiteral("title"), j.value(QStringLiteral("title"))},
                {QStringLiteral("subtitle"), j.value(QStringLiteral("subtitle"))},
                {QStringLiteral("seriesTitle"), j.value(QStringLiteral("seriesTitle"))},
                {QStringLiteral("season"), j.value(QStringLiteral("season"))},
                {QStringLiteral("episode"), j.value(QStringLiteral("episode"))},
                // play-while-arriving (2026-07-20): url + art ride to the page so a
                // live row can open the player on the same source it's pulling.
                {QStringLiteral("art"), j.value(QStringLiteral("art"))},
                {QStringLiteral("url"), j.value(QStringLiteral("url"))},
                // Function 0008 arriving-play continuity: DownloadStore::jobs() exports
                // Direct request headers + the growing .part path; forward both so
                // Main.qml::routeArrivingPlay(job) can hand the player the header-valid
                // source and the disk-first .part it is already pulling.
                {QStringLiteral("headers"), j.value(QStringLiteral("headers"))},
                {QStringLiteral("partPath"), j.value(QStringLiteral("partPath"))},
                {QStringLiteral("state"), j.value(QStringLiteral("state"))},
                {QStringLiteral("error"), j.value(QStringLiteral("error"))},
                {QStringLiteral("canRetry"), j.value(QStringLiteral("state")).toString()
                                                 == QStringLiteral("failed")},
                {QStringLiteral("ratio"), j.value(QStringLiteral("ratio")).toDouble()},
                {QStringLiteral("received"), j.value(QStringLiteral("received"))},
                {QStringLiteral("total"), j.value(QStringLiteral("total"))},
                {QStringLiteral("speed"), j.value(QStringLiteral("speed"))},
                {QStringLiteral("etaSec"), j.value(QStringLiteral("etaSec"))},
                {QStringLiteral("detail"), total > 0
                    ? QStringLiteral("%1 of %2 MB").arg(received / 1048576.0, 0, 'f', 0)
                                                   .arg(total / 1048576.0, 0, 'f', 0)
                    : QString()}
            });
        }
    }
    QHash<QString, bool> waiting;
    const auto admissions = transferQueue();
    for (const auto &entry : admissions) {
        const auto ticket = entry.toMap();
        if (!ticket.value("active").toBool())
            waiting.insert(ticket.value("key").toString(), ticket.value("held").toBool());
    }
    for (int i = 0; i < out.size(); ++i) {
        QVariantMap row = out[i].toMap();
        const QString world = row.value(QStringLiteral("world")).toString();
        const bool theatre = world == QStringLiteral("theatre");
        const QString id = row.value("id").toString();
        const QString item = row.value("itemKind").toString();
        QString key;
        if (theatre) key = "video:" + id;
        else if (item == "chapter") key = "chapter:" + id;
        else if (item == "volume") key = "volume-torrent:" + row.value("groupKey").toString();
        else if (item == "issue") key = waiting.contains("comic:" + id) ? "comic:" + id : "comic-torrent:" + id;
        else if (item == "edition") key = waiting.contains("book:" + id) ? "book:" + id : "book-torrent:" + id;
        // A volume pack has a single shared ticket. Do not present a
        // pack-wide pause as an individual volume action.
        const bool canHold = !theatre && item != "volume" && waiting.contains(key);
        if (waiting.contains(key)) {
            row.insert("transferKey", key);
            row.insert("state", waiting.value(key) ? "paused" : "queued");
        }
        const QString state = row.value(QStringLiteral("state")).toString();
        row.insert(QStringLiteral("itemKind"),
                   LocalDownloadsProjection::itemKind(row));
        row.insert(QStringLiteral("canPlay"), theatre
            && !row.value(QStringLiteral("url")).toString().isEmpty()
            && state != QStringLiteral("failed"));
        row.insert(QStringLiteral("canRetry"), theatre && state == QStringLiteral("failed"));
        row.insert("canPause", (theatre && (state == "downloading" || state == "resolving" || state == "queued"))
                               || (canHold && state == "queued"));
        row.insert("canResume", (theatre || canHold) && state == "paused");
        row.insert(QStringLiteral("canCancel"),
                   state != QStringLiteral("failed") && state != QStringLiteral("done"));
        row.insert(QStringLiteral("canDismiss"), theatre && state == QStringLiteral("failed"));
        out[i] = row;
    }
    for (const QVariantMap &failure : m_failures)
        out.append(failure);
    return out;
}

void LocalDownloads::retry(const QString &world, const QString &id) {
    if (world == QStringLiteral("theatre") && m_videos)
        m_videos->retryJob(id);
    // Other worlds: their engines discard failure payloads today - no blind retry.
}

void LocalDownloads::pause(const QString &world, const QString &id) {
    if (world == QStringLiteral("theatre") && m_videos)
        m_videos->pauseJob(id);
    else setWaitingHeld(world, id, true);
}

void LocalDownloads::resume(const QString &world, const QString &id) {
    if (world == QStringLiteral("theatre") && m_videos)
        m_videos->resumeJob(id);
    else setWaitingHeld(world, id, false);
}

void LocalDownloads::setWaitingHeld(const QString &world, const QString &id, bool held) {
    const auto jobs = activeJobs();
    for (const auto &value : jobs) {
        const auto row = value.toMap();
        if (row.value("world") == world && row.value("id") == id
            && row.value(held ? "canPause" : "canResume").toBool()) {
            holdTransfer(row.value("transferKey").toString(), held);
            return;
        }
    }
}

QVariantMap LocalDownloads::totals() const {
    const QVariantList t = tankobanItems();
    const QVariantList b = biblioItems();
    const QVariantList th = theatreItems();
    double bytes = 0;
    for (const QVariantList *lane : {&t, &b, &th})
        for (const QVariant &v : *lane)
            bytes += v.toMap().value(QStringLiteral("bytes")).toDouble();
    return {
        {QStringLiteral("items"), t.size() + b.size() + th.size()},
        {QStringLiteral("tankoban"), t.size()},
        {QStringLiteral("biblio"), b.size()},
        {QStringLiteral("theatre"), th.size()},
        {QStringLiteral("bytes"), bytes},
        {QStringLiteral("active"), [this]() {
            int live = 0;
            const QVariantList aj = activeJobs();
            for (const QVariant &v : aj)
                if (v.toMap().value(QStringLiteral("state")).toString()
                        != QStringLiteral("done"))
                    ++live;
            return live;
        }()}
    };
}

bool LocalDownloads::cancel(const QString &world, const QString &id) {
    const bool portableWorld = world == QStringLiteral("tankoban")
        || world == QStringLiteral("biblio")
        || world == QStringLiteral("theatre");
    if (portableWorld && !id.trimmed().isEmpty()
        && m_downloadIntents && m_downloadIntents->active()) {
        QString error;
        if (!m_downloadIntents->cancel(
                world.trimmed() + QLatin1Char('/') + id.trimmed(),
                &error)) {
            qWarning() << "Download cancellation intent was not persisted"
                       << world << id << error;
            return false;
        }
    }

    if (world == QStringLiteral("tankoban")) {
        // Volume-mode ids own the "tankoban:" namespace (VolumeRecord.id).
        if (m_volumes && id.startsWith(QStringLiteral("tankoban:"))) {
            m_volumes->cancel(id);
            return true;
        }
        if (m_manga && m_manga->statusOf(id).value(QStringLiteral("state")).toString()
                != QStringLiteral("none")) {
            m_manga->cancelDownload(id);
            return true;
        }
        if (!m_comics) return false;
        m_comics->cancelDownload(id);
    } else if (world == QStringLiteral("biblio")) {
        if (m_bookTorrents && id.size() == 40)
            return QMetaObject::invokeMethod(m_bookTorrents, "cancelDownload", Qt::DirectConnection, Q_ARG(QString, id));
        if (!m_books) return false;
        m_books->cancelDownload(id);
    } else if (world == QStringLiteral("theatre")) {
        // Exact-row discipline: drop the job the user clicked (active, queued,
        // or failed) - NEVER the no-arg active-job cancel (that call is the
        // player panel's own button and killed live downloads from here).
        if (!m_videos) return false;
        m_videos->cancelJob(id);
    } else {
        return false;
    }
    return true;
}

QVariantMap LocalDownloads::removeIncompleteDownloads() {
    QStringList errors;
    const auto collect = [&errors](const QVariantMap &result) {
        if (!result.value(QStringLiteral("success")).toBool())
            errors.append(result.value(QStringLiteral("message")).toString());
    };
    if (m_manga) collect(m_manga->removeIncompleteDownloads());
    if (m_books) collect(m_books->removeIncompleteDownloads());
    if (m_comics) collect(m_comics->removeIncompleteDownloads());
    return {{QStringLiteral("success"), errors.isEmpty()},
            {QStringLiteral("message"), errors.join(QLatin1Char('\n'))}};
}

QVariantMap LocalDownloads::dismissMissing(const QString &world, const QString &itemKind,
                                          const QString &id, const QString &expectedPath, qint64 expectedAddedAt) {
    if (world == QStringLiteral("tankoban")) {
        if (itemKind == QStringLiteral("volume") && m_volumes)
            return m_volumes->dismissMissingVolume(id, expectedPath, expectedAddedAt);
        if (itemKind == QStringLiteral("chapter") && m_manga)
            return m_manga->dismissMissingChapter(id, expectedPath, expectedAddedAt);
        if (itemKind == QStringLiteral("issue") && m_comics)
            return m_comics->dismissMissingIssue(id, expectedPath, expectedAddedAt);
    } else if (world == QStringLiteral("biblio")) {
        if (id.size() == 40 && m_bookTorrents) {
            QVariantMap result;
            if (QMetaObject::invokeMethod(m_bookTorrents, "dismissMissingBook", Qt::DirectConnection,
                                          Q_RETURN_ARG(QVariantMap, result), Q_ARG(QString, id),
                                          Q_ARG(QString, expectedPath), Q_ARG(qint64, expectedAddedAt)))
                return result;
        } else if (m_books) {
            return m_books->dismissMissingBook(id, expectedPath, expectedAddedAt);
        }
    } else if (world == QStringLiteral("theatre") && m_videos) {
        return m_videos->dismissMissingVideo(id, expectedPath, expectedAddedAt);
    }
    return {{QStringLiteral("success"), false},
            {QStringLiteral("message"), tr("This download could not be found.")}};
}

QVariantMap LocalDownloads::remove(const QString &world, const QString &id) {
    if (world == QStringLiteral("tankoban")) {
        if (m_volumes && id.startsWith(QStringLiteral("tankoban:"))) {
            return m_volumes->remove(id);
        }
        if (m_manga && m_manga->hasIndexedChapter(id)) {
            return m_manga->deleteChapter(id);
        }
        if (m_comics)
            return m_comics->deleteIssue(id);
    } else if (world == QStringLiteral("biblio")) {
        if (m_bookTorrents && id.size() == 40) {
            QVariantMap result;
            QMetaObject::invokeMethod(m_bookTorrents, "removeCompletedBook", Qt::DirectConnection,
                                      Q_RETURN_ARG(QVariantMap, result), Q_ARG(QString, id));
            return result;
        }
        if (m_books)
            return m_books->deleteBook(id);
    } else if (world == QStringLiteral("theatre")) {
        if (m_videos)
            return m_videos->removeVideo(id);
    }
    return {
        {QStringLiteral("success"), false},
        {QStringLiteral("message"), QStringLiteral("This download could not be found.")}
    };
}
