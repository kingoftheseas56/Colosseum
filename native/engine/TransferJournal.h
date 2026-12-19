#pragma once
#include <QDateTime>
#include <QFile>
#include <QJsonDocument>
#include <QSaveFile>
#include <QVariantMap>

// Application-thread recovery for owners without a durable request queue.
// Store source identities only. Network credentials and resolved links expire.
class TransferJournal {
public:
    static TransferJournal &instance() {
        static TransferJournal journal;
        return journal;
    }
    void open(const QString &path) {
        m_path = path;
        QFile file(path);
        const auto data = file.open(QIODevice::ReadOnly)
            ? QJsonDocument::fromJson(file.readAll()).toVariant().toMap() : QVariantMap{};
        m_requests = data.value("requests").toMap();
        m_order = data.value("order").toStringList();
        m_held = data.value("held").toStringList();
        m_events = data.value("events").toList();
        m_suspended = data.value("suspended").toBool();
    }
    bool suspended() const { return m_suspended; }
    void suspend(bool value) { m_suspended = value; save(); }
    bool held(const QString &key) const { return m_held.contains(key); }
    void hold(const QString &key, bool value) {
        if (key.isEmpty() || held(key) == value) return;
        if (value) m_held.append(key);
        else m_held.removeAll(key);
        event(key, value ? "paused" : "resumed");
    }
    QStringList order() const { return m_order; }
    void track(const QString &key) {
        if (m_path.isEmpty() || key.isEmpty() || key.startsWith("music:") || m_order.contains(key)) return;
        m_order.append(key);
        event(key, "queued");
    }
    void prioritize(const QString &key) {
        if (key.isEmpty() || key.startsWith("music:")) return;
        m_order.removeAll(key);
        m_order.prepend(key);
        event(key, "prioritized");
    }
    // Stepping aside keeps the request and sends it behind everything waiting.
    void defer(const QString &key) {
        if (!m_order.removeAll(key)) return;
        m_order.append(key);
        save();
    }
    void remember(const QString &key, QVariantMap request) {
        if (m_path.isEmpty()) return;
        request.remove("failed");
        m_requests.insert(key, request);
        if (m_order.contains(key)) save();
        else track(key);
    }
    QVariantMap request(const QString &key) const { return m_requests.value(key).toMap(); }
    void settle(const QString &key, const QString &state) {
        auto data = request(key);
        if (!m_order.contains(key) && data.isEmpty()) return;
        m_order.removeAll(key);
        m_held.removeAll(key);
        if (state == "failed" && !data.isEmpty()) {
            data["failed"] = true;
            m_requests.insert(key, data);
        } else m_requests.remove(key);
        event(key, state);
    }
    QVariantList events() const { return m_events; }
    QStringList keys() const { return m_requests.keys(); }
    bool healthy() const { return m_healthy; }
    void event(const QString &key, const QString &state) {
        if (key.isEmpty() || m_path.isEmpty()) return;
        m_events.prepend(QVariantMap{{"key", key}, {"state", state},
                                     {"time", QDateTime::currentMSecsSinceEpoch()}});
        while (m_events.size() > 256) m_events.removeLast();
        save();
    }
private:
    void save() {
        if (m_path.isEmpty()) return;
        QSaveFile file(m_path);
        const auto bytes = QJsonDocument::fromVariant(QVariantMap{
            {"requests", m_requests}, {"order", m_order}, {"held", m_held},
            {"events", m_events}, {"suspended", m_suspended}}).toJson(QJsonDocument::Compact);
        m_healthy = file.open(QIODevice::WriteOnly) && file.write(bytes) == bytes.size() && file.commit();
        if (!m_healthy) qWarning("Unable to checkpoint the download queue");
    }
    QString m_path;
    QStringList m_order, m_held;
    QVariantList m_events;
    QVariantMap m_requests;
    bool m_suspended = false, m_healthy = true;
};
