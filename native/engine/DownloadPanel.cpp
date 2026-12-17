#include "DownloadPanel.h"
#include "AudiobookDownloader.h"
#include "BookDownloader.h"
#include "ComicDownloader.h"
#include "DownloadBandwidth.h"
#include "LocalDownloads.h"
#include "MangaDownloader.h"
#include "../player/downloadstore.h"
#include "../torrent/BookTorrents.h"
#include "../torrent/engine/TorrentEngine.h"
#include "../vinyl/VinylAlbumTorrents.h"
#include <QJsonArray>
#include <QJsonObject>
#include <QSettings>
#include <QUrl>

namespace {
TransferJournal &journal() { return TransferJournal::instance(); }
DownloadQueue &queue() { return DownloadQueue::instance(); }

template<class T>
void watch(QObject *context, T *owner, const QString &prefix)
{
    auto close = [prefix](const QString &id, const QString &state) {
        QString key = prefix + id;
        if (prefix == "audiobook:" && journal().request(key).isEmpty()) {
            for (const auto &candidate : journal().keys())
                if (candidate.startsWith(prefix) && journal().request(candidate).value("signal") == id) {
                    key = candidate;
                    break;
                }
        }
        journal().settle(key, state);
        DownloadBandwidth::instance().setGroupLimit(key, 0);
    };
    QObject::connect(owner, &T::finished, context, [close](const QString &id) { close(id, "completed"); });
    QObject::connect(owner, &T::removed, context, [close](const QString &id) { close(id, "removed"); });
    QObject::connect(owner, &T::failed, context, [close](const QString &id, const QString &reason) {
        close(id, reason == "cancelled by user" ? "cancelled" : "failed");
    });
}

QString transfer(const QVariantMap &row)
{
    const auto id = row.value("id").toString();
    if (row.value("world") == "theatre") return "video:" + id;
    if (row.value("world") == "biblio") return (id.size() == 40 ? "book-torrent:" : "book:") + id;
    if (row.value("itemKind") == "volume") return "volume-torrent:" + row.value("groupKey").toString();
    if (row.value("groupUnit") == "comic-pack") return "comic-pack:" + row.value("groupKey").toString();
    if (row.value("kind") == "comic" || row.value("itemKind") == "issue"
        || !journal().request("comic:" + id).isEmpty()) return "comic:" + id;
    return "chapter:" + id;
}
}

DownloadPanel::DownloadPanel(LocalDownloads *l, MangaDownloader *m, BookDownloader *b,
                             BookTorrents *t, ComicDownloader *c, AudiobookDownloader *a,
                             DownloadStore *d, VinylAlbumTorrents *v, TorrentEngine *e, QObject *parent)
    : QObject(parent), local(l), chapters(m), books(b), editions(t), comics(c), audio(a),
      media(d), albums(v), engine(e)
{
    watch(this, chapters, "chapter:");
    watch(this, books, "book:");
    watch(this, editions, "book-torrent:");
    watch(this, comics, "comic:");
    watch(this, audio, "audiobook:");
    connect(local, &LocalDownloads::changed, this, &DownloadPanel::changed);
    connect(albums, &VinylAlbumTorrents::changed, this, &DownloadPanel::changed);
    connect(media, &DownloadStore::changed, this, &DownloadPanel::changed);
    connect(audio, &AudiobookDownloader::activeCountChanged, this, &DownloadPanel::changed);
    connect(audio, &AudiobookDownloader::failuresChanged, this, &DownloadPanel::changed);
    connect(audio, &AudiobookDownloader::progress, this, &DownloadPanel::changed);
    limits = QSettings().value("downloads/schedule").toMap();
    connect(local, &LocalDownloads::downloadLimitChanged, this, &DownloadPanel::tick);
    auto *timer = new QTimer(this);
    connect(timer, &QTimer::timeout, this, &DownloadPanel::tick);
    timer->start(5000);
    tick();
    QTimer::singleShot(0, this, [this] {
        const auto order = journal().order();
        for (const auto &key : order)
            if (!journal().request(key).isEmpty()) replay(key);
    });
}

void DownloadPanel::setScope(const QString &value)
{
    scope = value;
    emit changed();
}

void DownloadPanel::replay(const QString &key)
{
    auto r = journal().request(key);
    if (r.isEmpty()) return;
    const auto id = key.mid(key.indexOf(':') + 1);
    auto s = [&r](const char *name) { return r.value(name).toString(); };
    if (key.startsWith("chapter:"))
        chapters->downloadChapter(id, s("series"), s("title"), s("label"));
    else if (key.startsWith("book:"))
        books->downloadBook(id, s("name"), s("title"), r.value("bytes").toDouble(), s("author"));
    else if (key.startsWith("book-torrent:"))
        editions->download(id, s("title"), s("author"));
    else if (key.startsWith("comic:")) {
        const QUrl page(s("page"));
        if (page.scheme() != "https" || (page.host() != "getcomics.org" && page.host() != "getcomics.info")
            || !page.userInfo().isEmpty() || page.hasQuery() || page.hasFragment()) {
            journal().settle(key, "failed");
            return;
        }
        comics->downloadIssue(id, s("page"), s("series"), s("title"), s("label"), r.value("bytes").toDouble());
    } else if (key.startsWith("audiobook:")) {
        if (r.value("legacy").toBool())
            audio->downloadAudiobook(s("pairKey"), s("infoHash"), s("title"), s("author"), s("bookId"), s("bookPath"));
        else audio->downloadRecording(r);
    }
}

QVariantList DownloadPanel::activity() const { return journal().events(); }

QVariantList DownloadPanel::jobs() const
{
    QHash<QString, QVariantMap> tickets;
    for (const auto &value : queue().snapshot()) {
        const auto t = value.toMap();
        tickets.insert(t.value("key").toString(), t);
    }
    QVariantList rows;
    QSet<QString> seen;
    const auto order = journal().order();
    auto append = [&](const QVariantMap &src, QString ticket, const QString &world) {
        const auto id = src.value("id").toString();
        if (id.isEmpty()) return;
        if (ticket.startsWith("comic:") && tickets.contains("comic-torrent:" + id))
            ticket = "comic-torrent:" + id;
        const bool volume = ticket.startsWith("volume-torrent:");
        const bool pack = ticket.startsWith("comic-pack:");
        const bool album = ticket.startsWith("album:");
        const bool music = ticket.startsWith("music:");
        const bool video = ticket.startsWith("video:");
        const QString key = volume ? "volume:" + id : pack ? "edition:" + id : (album || music) ? scope + "/" + ticket : ticket;
        if (seen.contains(key)) return;
        seen.insert(key);
        const auto t = tickets.value(ticket);
        QVariantMap row{{"key", key}, {"id", id}, {"world", world}, {"transfer", ticket},
                        {"position", order.indexOf(ticket)}, {"shared", volume || pack},
                        {"reservedBytes", t.value("reservedBytes", 0)}};
        for (auto name : {"title", "author", "kind", "itemKind", "state", "received", "total", "ratio",
                          "speed", "etaSec", "parallel", "resumable", "retryCount", "torrentRoute", "detail"})
            if (src.contains(name)) row.insert(name, src.value(name));
        const bool pending = !journal().request(ticket).isEmpty() && src.value("state") == "queued";
        if (t.value("held").toBool() || (pending && journal().held(ticket))) row["state"] = "paused";
        const auto state = row.value("state").toString();
        const bool failed = state == "failed";
        const bool live = !failed && state != "done" && state != "seeding";
        const bool admitted = t.value("active").toBool() || t.value("stopped").toBool();
        const bool torrent = t.value("torrent").toBool();
        const bool payload = state == "downloading" || state == "paused" || state == "queued" || state == "resolving";
        const QString hash = album && !failed ? id : t.value("hash").toString();
        const bool ready = !ticket.startsWith("audiobook:") || !torrent || state == "downloading" || state == "paused";
        const bool controllable = pending || album || video || music || (ready && !t.isEmpty() && (!torrent || !hash.isEmpty()));
        row["canPause"] = live && payload && controllable && state != "paused";
        row["canResume"] = live && controllable && state == "paused";
        row["canCancel"] = live;
        row["canRetry"] = failed && (video || music || journal().request(ticket).value("failed").toBool());
        row["canPrioritize"] = state == "queued" && (pending || video || music || !t.isEmpty());
        row["canInspectTorrent"] = !hash.isEmpty();
        row["hash"] = hash;
        row["admitted"] = (admitted && ready && payload) || (album && state == "downloading");
        rows.append(row);
    };
    for (auto value : local->activeJobs()) {
        const auto row = value.toMap();
        const auto world = row.value("world").toString();
        if (world != "theatre") append(row, transfer(row), world);
    }
    auto add = [&](const QVariantList &list, const QString &prefix, const QString &world) {
        for (auto value : list) {
            const auto row = value.toMap();
            append(row, prefix + row.value("id").toString(), world);
        }
    };
    add(media->jobs(), "video:", "theatre");
    add(media->musicJobs(scope), "music:", "vinyl");
    add(albums->activeDownloads(), "album:", "vinyl");
    add(albums->seedingAlbums(), "album:", "vinyl");
    add(audio->activeDownloads(), "audiobook:", "biblio");
    for (const auto &key : journal().keys()) {
        const auto request = journal().request(key);
        if (!request.value("failed").toBool() || seen.contains(key)) continue;
        append({{"id", key.mid(key.indexOf(':') + 1)}, {"title", request.value("title")}, {"state", "failed"}},
               key, key.startsWith("book") || key.startsWith("audiobook:") ? "biblio" : "tankoban");
    }
    return rows;
}

QVariantMap DownloadPanel::find(const QString &key) const
{
    for (const auto &value : jobs())
        if (value.toMap().value("key") == key) return value.toMap();
    return {};
}

QVariantMap DownloadPanel::inspect(const QString &key) const
{
    auto row = find(key);
    const auto hash = row.value("hash").toString();
    if (hash.isEmpty() || !engine->hasTorrent(hash)) return row;
    const auto info = engine->torrentDetails(hash);
    QVariantMap general{{"name", info.name}, {"size", info.totalSize}, {"pieceCount", info.pieceCount},
                        {"pieceSize", info.pieceSize}, {"availability", info.availability},
                        {"ratio", info.shareRatio}, {"path", info.savePath}, {"created", info.created}};
    for (const auto &s : engine->allStatuses()) {
        if (s.infoHash != hash) continue;
        general.insert(QVariantMap{{"state", s.stateString}, {"peers", s.numPeers}, {"seeds", s.numSeeds},
            {"downloadBps", s.downloadRate}, {"uploadBps", s.uploadRate}, {"downloadLimitBps", s.dlLimit},
            {"uploadLimitBps", s.ulLimit}, {"forced", s.forceStarted}, {"position", s.queuePosition},
            {"received", s.totalDone}, {"wanted", s.totalWanted}});
        if (s.stateString == "downloading" && !s.downloadRate)
            general["waitingFor"] = !s.numPeers ? "peers" : info.availability < 1 ? "pieces" : "data";
    }
    QVariantList trackers, peers;
    for (const auto &t : engine->trackersFor(hash))
        trackers.append(QVariantMap{{"host", QUrl(t.url).host()}, {"tier", t.tier}, {"state", t.status},
                                    {"peers", t.peers}, {"seeds", t.seeds}, {"next", t.nextAnnounce}});
    for (const auto &p : engine->peersFor(hash))
        peers.append(QVariantMap{{"client", p.client}, {"connection", p.connection}, {"flags", p.flags},
            {"progress", p.progress}, {"downloadBps", p.downSpeed}, {"uploadBps", p.upSpeed},
            {"downloaded", p.downloaded}, {"uploaded", p.uploaded}});
    row["general"] = general;
    row["files"] = engine->torrentFiles(hash).toVariantList();
    row["trackers"] = trackers;
    row["peers"] = peers;
    return row;
}

QVariantList DownloadPanel::apply(const QStringList &keys, const QString &action, const QVariantMap &options)
{
    QVariantList results;
    QSet<QString> handled;
    for (const auto &key : keys) {
        const auto row = find(key);
        const auto target = action == "cancel" || action == "dismiss" || action == "retry" ? key : row.value("transfer").toString();
        const bool duplicate = !target.isEmpty() && handled.contains(target);
        const bool ok = !row.isEmpty() && !duplicate && dispatch(row, action, options);
        if (ok) handled.insert(target);
        results.append(QVariantMap{{"key", key}, {"accepted", ok}, {"duplicate", duplicate}});
    }
    emit changed();
    return results;
}

bool DownloadPanel::dispatch(const QVariantMap &row, const QString &action, const QVariantMap &options)
{
    const auto id = row.value("id").toString();
    const auto world = row.value("world").toString();
    const auto ticket = row.value("transfer").toString();
    const auto hash = row.value("hash").toString();
    const bool album = ticket.startsWith("album:");
    const bool recording = ticket.startsWith("audiobook:");
    const bool track = ticket.startsWith("music:");
    const bool video = ticket.startsWith("video:");
    const bool admitted = row.value("admitted").toBool();
    if (action == "cancel" && row.value("canCancel").toBool()) {
        if (album) albums->cancelDownload(id, scope);
        else if (track) media->cancelJob(id);
        else if (recording) audio->cancelDownload(id);
        else return local->cancel(world, id);
        return true;
    }
    if (action == "dismiss" && row.value("state") == "failed") {
        if (album) albums->dismissFailure(id, scope);
        else if (track || video) media->cancelJob(id);
        else if (recording) audio->dismissFailure(id);
        else local->dismissFailure(world, id);
        journal().settle(ticket, "dismissed");
        return true;
    }
    if (action == "retry" && row.value("canRetry").toBool()) {
        if (video || track) media->retryJob(id);
        else replay(ticket);
        return true;
    }
    auto reconsider = [&] {
        if (ticket.startsWith("chapter:")) chapters->downloadLocationAvailable();
        else if (ticket.startsWith("audiobook:")) audio->downloadLocationAvailable();
        else if (ticket.startsWith("comic:")) comics->reconsiderQueue();
        else if (ticket.startsWith("book:")) books->downloadLocationAvailable();
    };
    if (action == "prioritize" && row.value("canPrioritize").toBool()) {
        if (video || track) {
            if (!media->downloadNext(id)) return false;
            queue().prioritize(ticket);
            return true;
        }
        if (!queue().prioritize(ticket)) {
            if (journal().request(ticket).isEmpty()) return false;
            journal().prioritize(ticket);
        }
        reconsider();
        return true;
    }
    if (action == "pause" || action == "resume") {
        const bool pause = action == "pause";
        if (!row.value(pause ? "canPause" : "canResume").toBool()) return false;
        if (album) {
            if (pause) albums->pauseDownload(id, scope);
            else albums->resumeDownload(id, scope);
        } else if (video || track) {
            if (pause) media->pauseJob(id);
            else media->resumeJob(id);
        } else if (!admitted) {
            if (!queue().hold(ticket, pause)) {
                if (journal().request(ticket).isEmpty()) return false;
                journal().hold(ticket, pause);
            }
            reconsider();
        } else {
            if (!hash.isEmpty() && !engine->hasTorrent(hash)) return false;
            if (!queue().pauseActive(ticket, pause, [e = QPointer<TorrentEngine>(engine), hash] {
                    if (e && !hash.isEmpty()) e->resumeTorrent(hash);
                })) return false;
            if (pause && !hash.isEmpty()) engine->pauseTorrent(hash);
        }
        return true;
    }
    if (action == "seed" && album && options.contains("seconds") && options.contains("ratio"))
        return albums->setSeedLimit(id, scope, options.value("ratio").toDouble(), options.value("seconds").toInt());
    if (action == "limits" && options.contains("downloadKiB")) {
        const int down = options.value("downloadKiB").toInt();
        const int up = options.value("uploadKiB", 0).toInt();
        if (down < 0 || up < 0 || down > 1048576 || up > 1048576) return false;
        if (!hash.isEmpty() && engine->hasTorrent(hash)) engine->setSpeedLimits(hash, down * 1024, up * 1024);
        else if (!up && (video || track || ticket.startsWith("chapter:") || ticket.startsWith("book:")
                          || ticket.startsWith("comic:") || recording) && hash.isEmpty())
            DownloadBandwidth::instance().setGroupLimit(video || track ? "media:" + id : ticket, down * 1024);
        else return false;
        return true;
    }
    if (hash.isEmpty() || !engine->hasTorrent(hash) || !admitted || row.value("state") == "paused") return false;
    if (action == "announce") engine->forceReannounce(hash);
    else if (action == "connections" && options.contains("count"))
        return engine->setConnectionLimit(hash, options.value("count").toInt());
    else if (action == "recheck") engine->forceRecheck(hash);
    else if (action == "sequential" && options.contains("enabled"))
        engine->setSequentialDownload(hash, options.value("enabled").toBool());
    else if (action == "force" && options.contains("enabled")) {
        if (options.value("enabled").toBool()) engine->forceStart(hash);
        else engine->resumeTorrent(hash);
    } else if (action == "position" && options.contains("index"))
        return engine->setQueuePosition(hash, options.value("index").toInt());
    else if (action == "priority" && options.contains("index")) {
        // The media owner alone may change the selected set. Changing a
        // positive weight must never opt another file in or out.
        const int index = options.value("index").toInt();
        const int weight = options.value("weight").toInt();
        QVector<int> weights;
        for (const auto &f : engine->torrentFiles(hash)) weights.append(f.toObject().value("priority").toInt());
        if (index < 0 || index >= weights.size() || !weights[index] || weight < 1 || weight > 7) return false;
        weights[index] = weight;
        engine->setFilePriorities(hash, weights);
    } else return false;
    return true;
}

QVariantMap DownloadPanel::policy() const
{
    auto p = limits;
    p["active"] = alternate;
    p["effectiveDownloadKiB"] = DownloadBandwidth::instance().limitKiB();
    p["effectiveUploadKiB"] = lastUpload;
    p["journalHealthy"] = journal().healthy();
    return p;
}

bool DownloadPanel::setPolicy(const QVariantMap &options)
{
    auto next = limits;
    for (auto it = options.begin(); it != options.end(); ++it) {
        if (it.key() == "enabled") next[it.key()] = it.value().toBool();
        else {
            const bool minute = it.key() == "startMinute" || it.key() == "endMinute";
            if (!minute && it.key() != "uploadKiB" && it.key() != "alternateDownloadKiB"
                && it.key() != "alternateUploadKiB") return false;
            bool ok = false;
            int n = it.value().toInt(&ok);
            if (!ok || n < 0 || n > (minute ? 1439 : 1048576)) return false;
            next[it.key()] = n;
        }
    }
    limits = next;
    QSettings().setValue("downloads/schedule", limits);
    tick();
    emit changed();
    return true;
}

void DownloadPanel::tick()
{
    albums->reapSeeds();
    const int minute = QTime::currentTime().msecsSinceStartOfDay() / 60000;
    const int start = limits.value("startMinute").toInt(), end = limits.value("endMinute").toInt();
    const bool useAlt = limits.value("enabled").toBool()
        && (start <= end ? minute >= start && minute < end : minute >= start || minute < end);
    const int down = useAlt ? limits.value("alternateDownloadKiB").toInt()
                            : QSettings().value("downloads/limitKiB", 0).toInt();
    const int up = qBound(0, limits.value(useAlt ? "alternateUploadKiB" : "uploadKiB").toInt(), 1048576);
    auto &budget = DownloadBandwidth::instance();
    if (alternate == useAlt && budget.limitKiB() == down && lastUpload == up) return;
    alternate = useAlt;
    if (budget.limitKiB() != down) budget.setLimitKiB(down);
    if (lastUpload != up) engine->setGlobalSpeedLimits(-1, up * 1024);
    lastUpload = up;
    emit changed();
}
