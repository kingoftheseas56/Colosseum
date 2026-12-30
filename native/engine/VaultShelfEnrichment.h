#pragma once

#include "VaultIndex.h"

#include <QHash>
#include <QObject>
#include <QQueue>
#include <QTimer>
#include <memory>

class VaultConfig;
namespace VaultKit { struct CancellationToken; }

// Read artwork and admission off-thread for files the index has already published.
class VaultShelfEnrichment final : public QObject
{
    Q_OBJECT

public:
    VaultShelfEnrichment(VaultIndex* index, VaultConfig* config, QObject* parent);
    ~VaultShelfEnrichment() override;

    void enqueue(const QList<VaultIndex::FileRow>& rows);
    void prioritize(const QStringList& groupKeys);
    void refresh();
    void beginScan() { m_attempted.clear(); }
    void pause();
    void stop();
    bool busy() const;

signals:
    void videoReady(const QStringList& groupKeys);
    void drained();

private:
    void schedule();
    void runBatch();
    void finishIfIdle();
    void queueRow(const VaultIndex::FileRow& row, bool priority);

    VaultIndex* m_index;
    VaultConfig* m_config;
    QTimer m_timer;
    // Every changed() re-identifies the library and reloads the shelves. A long run of
    // "this file plays" results shares one announcement instead of one per file.
    QTimer m_announceTimer;
    QHash<QString, VaultIndex::FileRow> m_pending;
    QHash<QString, VaultIndex::FileRow> m_attempted;
    QHash<QString, VaultIndex::FileRow> m_inFlight;
    QQueue<QString> m_books;
    QQueue<QString> m_videos;
    QStringList m_priority;
    std::shared_ptr<VaultKit::CancellationToken> m_cancel;
    bool m_preferBooks = true;
    bool m_stopped = false;
};
