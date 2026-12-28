#include "FeriaTrackerBaselineValidation.h"
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QTextStream>

int main(int argc, char **argv)
{
    if (argc != 2) return 2;
    QFile file(QString::fromLocal8Bit(argv[1]));
    if (!file.open(QIODevice::ReadOnly) || file.size() > 5 * 1024 * 1024) return 2;
    const auto rows = file.readAll().split('\n');
    const QByteArray prefix("#define FERIA_TRACKER_BASELINE_COUNT ");
    qsizetype expected = 0;
    qsizetype declared = 0;
    QStringList chunks;
    for (auto row : rows) {
        if (row.startsWith("// Count: ")) {
            bool ok = false;
            declared = row.mid(10).toLongLong(&ok);
            if (!ok) return 2;
        } else if (row.startsWith("// ") || row.isEmpty()) {
            continue;
        } else if (row.startsWith(prefix)) {
            bool ok = false;
            if (expected) return 2;
            expected = row.mid(prefix.size()).toLongLong(&ok);
            if (!ok) return 2;
        } else {
            if (!row.endsWith(',') || !row.startsWith('"')) return 2;
            row.chop(1);
            QJsonParseError error;
            const auto doc = QJsonDocument::fromJson("[" + row + "]", &error);
            if (error.error != QJsonParseError::NoError || !doc.isArray()
                || doc.array().size() != 1 || !doc.array().at(0).isString()) return 2;
            chunks.append(doc.array().at(0).toString());
        }
    }
    if (declared != expected) return 2;
    const auto domains = FeriaRequestRules::validateTrackerChunks(chunks, expected);
    QTextStream(stdout) << "native count " << domains.size() << " expected " << expected << Qt::endl;
    return domains.size() == expected && expected > 0 ? 0 : 2;
}
