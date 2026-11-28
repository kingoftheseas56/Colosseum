#include "VaultPageStore.h"

#include "CbzArchive.h"

#include <QVariantMap>

VaultPageStore::VaultPageStore(QObject* parent) : QObject(parent) {}

QVariantList VaultPageStore::localPages(const QString& archivePath) const
{
    QVariantList out;
    const auto entries = MangaTankoban::ComicArchive::imageEntries(archivePath);
    if (entries.isEmpty())
        return out; // corrupt / unreadable — the reader shows nothing, never a wedge

    for (int i = 0; i < entries.size(); ++i) {
        out.append(QVariantMap{
            {QStringLiteral("index"), i},
            {QStringLiteral("archive"), archivePath},
            {QStringLiteral("entry"), entries.at(i).name},
            {QStringLiteral("group"), 0},
        });
    }
    return out;
}
