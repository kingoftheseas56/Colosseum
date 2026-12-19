#pragma once

#include "TransferJournal.h"
#include <QCoreApplication>
#include <QPointer>
#include <QStorageInfo>
#include <QTimer>
#include <QVariantMap>
#include <functional>
#include <memory>
#include <utility>

// One admission queue on the application thread. The existing downloaders
// still own jobs, persistence and cancellation. A ticket lives exactly as
// long as its job needs a slot. Playback, metadata probes and seeding are
// deliberately outside the payload budget.
class DownloadQueue {
public:
    struct Entry;
    using Ticket = std::shared_ptr<Entry>;
    using Wake = std::function<void()>;

    struct Entry {
        QPointer<QObject> owner;
        QString key;
        Wake wake;
        QString volume, hash;
        qint64 reserved = 0;
        bool stopped = false;
        bool running = false;
        bool torrent = false;
        bool held = false;
        bool yielded = false; // stepped aside: admitted after everything else
        void written(qint64 bytes) { reserved = qMax<qint64>(0, reserved - bytes); }
        ~Entry() { DownloadQueue::instance().remove(this); }
    };

    static DownloadQueue &instance() {
        static DownloadQueue queue;
        return queue;
    }

    // Only the head eligible under a backend's local limits competes.
    // A deferred wake must repeat those checks and call enter again.
    bool enter(Ticket &ticket, QObject *owner, const QString &key, Wake wake, bool yielded = false) {
        Q_ASSERT(!qApp || qApp->thread() == owner->thread());
        if (!ticket) {
            ticket = std::make_shared<Entry>();
            ticket->key = key;
            ticket->owner = owner;
            auto &journal = TransferJournal::instance();
            journal.track(key);
            ticket->held = journal.held(key);
            ticket->yielded = yielded;
            m_entries.append(ticket.get());
            schedule();
        }
        if (ticket->running) return true;
        if (ticket->stopped) return false;
        ticket->wake = std::move(wake);
        if (next() != ticket.get()) return false;
        ticket->running = true;
        ticket->wake = {};
        schedule();
        return true;
    }

    bool enterTorrent(Ticket &ticket, QObject *owner, const QString &key, Wake wake) {
        if (!enter(ticket, owner, key, std::move(wake))) return false;
        ticket->torrent = true;
        return true;
    }
    int torrentJobs() const {
        int count = 0;
        for (auto *entry : m_entries)
            if (entry->owner && entry->running && entry->torrent) ++count;
        return count;
    }

    int limit() const { return m_limit; }
    void setLimit(int value) {
        m_limit = qBound(1, value, 16);
        schedule();
    }
    void setSuspended(bool value) { m_suspended = value; TransferJournal::instance().suspend(value); schedule(); }
    bool suspended() const { return m_suspended; }
    // Every place is taken and something admissible is waiting.
    bool crowded() const { return next(true) != nullptr; }
    void observe(QObject *owner, Wake changed) {
        m_observer = owner;
        m_changed = std::move(changed);
    }
    bool prioritize(const QString &key) {
        for (auto *entry : std::as_const(m_entries)) {
            if (entry->key == key && !entry->running) {
                TransferJournal::instance().prioritize(key);
                entry->yielded = false;
                m_entries.move(m_entries.indexOf(entry), 0);
                schedule();
                return true;
            }
        }
        return false;
    }
    bool hold(const QString &key, bool value) {
        for (auto *entry : std::as_const(m_entries)) {
            if (entry->key == key && !entry->running && !entry->stopped) {
                TransferJournal::instance().hold(key, value);
                entry->held = value;
                schedule();
                return true;
            }
        }
        return false;
    }
    // An admitted pause retains the owning job and releases its global slot.
    // Resumption competes for admission before the network is unblocked.
    bool pauseActive(const QString &key, bool pause, Wake resume) {
        for (auto *entry : std::as_const(m_entries)) {
            if (entry->key != key || (!entry->running && !entry->stopped)) continue;
            entry->held = pause;
            entry->running = false;
            entry->stopped = true;
            entry->wake = [entry, resume] {
                entry->running = true;
                entry->stopped = false;
                if (resume) resume();
            };
            TransferJournal::instance().hold(key, pause);
            schedule();
            return true;
        }
        return false;
    }
    bool stopped(const QString &key) const {
        for (auto *entry : m_entries)
            if (entry->stopped && entry->key == key) return true;
        return false;
    }
    Entry *torrentEntry(const QString &hash) const {
        for (auto *entry : m_entries)
            if (!hash.isEmpty() && entry->torrent && entry->hash == hash) return entry;
        return nullptr;
    }
    bool reserve(const Ticket &ticket, const QString &path, qint64 remaining) {
        return reserveEntry(ticket.get(), path, remaining);
    }
    bool reserveEntry(Entry *ticket, const QString &path, qint64 remaining) {
        if (!ticket) return fits(path, remaining);
        const QStorageInfo disk(path);
        auto free = disk.bytesAvailable();
        if (!disk.isValid() || !disk.isReady() || free < 0) return true;
        for (auto *other : std::as_const(m_entries)) {
            if (other == ticket || other->volume != disk.rootPath()) continue;
            if (other->reserved > free) return false;
            free -= other->reserved;
        }
        if (remaining > free) return false;
        ticket->reserved = qMax<qint64>(0, remaining);
        ticket->volume = disk.rootPath();
        return true;
    }
    QVariantList snapshot() const {
        QVariantList rows;
        for (const auto *entry : m_entries)
            if (entry->owner)
                rows.append(QVariantMap{{"key", entry->key}, {"active", entry->running},
                                        {"held", entry->held}, {"stopped", entry->stopped},
                                        {"torrent", entry->torrent}, {"hash", entry->hash},
                                        {"reservedBytes", entry->reserved}});
        return rows;
    }

    static bool fits(const QString &path, qint64 remaining) {
        if (remaining <= 0) return true;
        const QStorageInfo disk(path);
        const auto free = disk.bytesAvailable();
        return !disk.isValid() || !disk.isReady() || free < 0 || remaining <= free;
    }

private:
    DownloadQueue() = default;
    Entry *next(bool whenFull = false) const {
        if (m_suspended) return nullptr;
        int active = 0;
        Entry *candidate = nullptr;
        const auto order = TransferJournal::instance().order();
        qsizetype best = order.size() + 2;
        for (auto *entry : m_entries) {
            if (!entry->owner) continue;
            if (entry->running) ++active;
            else if (!entry->held && entry->wake) {
                auto rank = order.indexOf(entry->key);
                if (rank < 0) rank = order.size();
                if (entry->yielded) rank = order.size() + 1;
                if (rank < best) { best = rank; candidate = entry; }
            }
        }
        return (active >= m_limit) == whenFull ? candidate : nullptr;
    }
    void remove(Entry *entry) {
        m_entries.removeOne(entry);
        schedule();
    }
    // Never promote from a destructor or while a backend is mutating its
    // container. A blocked owner can re-arm when its drive/profile returns.
    void schedule() {
        if (m_pending || !qApp || QCoreApplication::closingDown()) return;
        m_pending = true;
        QTimer::singleShot(0, qApp, [this] {
            m_pending = false;
            while (auto *entry = next()) {
                auto wake = std::exchange(entry->wake, {});
                wake();
            }
            if (m_observer && m_changed) m_changed();
        });
    }

    QList<Entry *> m_entries;
    QPointer<QObject> m_observer;
    Wake m_changed;
    int m_limit = 3;
    bool m_pending = false;
    bool m_suspended = false;
};
