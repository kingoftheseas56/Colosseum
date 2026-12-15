// Qt Core console replay. Pass a directory of the private FourSignals JSON fixtures.
// Output contains the accepted candidate IDs and evidence for each provider combination.
#include "BiblioMatching.h"
#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QRegularExpression>
#include <cstdio>

using namespace BiblioMatching;

static QJsonDocument load(const QDir &dir, QString file)
{
    QFile input(dir.filePath(file + ".json"));
    if (!input.open(QIODevice::ReadOnly))
        qFatal("Missing %s", qPrintable(file));
    auto doc = QJsonDocument::fromJson(input.readAll());
    if (doc.isNull())
        qFatal("Invalid %s", qPrintable(file));
    return doc;
}

static QString reason(Match m)
{
    switch (m) {
    case Match::TitleAuthor: return "title-author";
    case Match::SeriesPosition: return "series";
    case Match::Description: return "description";
    case Match::Alias: return "alias";
    default: return {};
    }
}

int main(int argc, char **argv)
{
    if (argc < 2 || argc > 3)
        return 2;
    QDir dir(QString::fromLocal8Bit(argv[1]));
    auto books = load(dir, "books").array();
    const auto pool = load(dir, "pool").array();
    const auto desc = load(dir, "descriptions").object();
    const auto extra = load(dir, "extra").object();
    auto google = load(dir, "google").object();
    auto wiki = load(dir, "wiki").object();
    const auto languages = load(dir, "languages").object();
    const auto expanded = argc == 3 ? load(dir, QString::fromLocal8Bit(argv[2])).object() : QJsonObject{};
    auto entities = load(dir, "entities").object();
    QJsonArray output;
    for (QJsonValue entry : books) {
        auto k = entry["k"].toString();
        if (!pool[0].toObject().contains(k) || !google.contains(k) || !wiki.contains(k))
            qFatal("Incomplete input for %s", qPrintable(k));
        Work original;
        original.title = entry["t"].toString();
        original.authors = entry["p"].toString().split(QRegularExpression(" & | and "));
        original.descriptions.append(desc[k]["text"].toString());
        original.openLibraryWork = entry["src"]["openlibrary"].toString().section('/', -1);
        QJsonObject row{{"key",k},{"group",entry["group"]},{"title",original.title},
                        {"candidates",pool[0][k].toArray().size()}};
        for (auto mode : QStringList{"base","google","wiki","both"}) {
            Work book = original;
            if (mode == "google" || mode == "both")
                row["googleRecords"] = addGoogleBooks(book, google[k].toObject());
            if (mode == "wiki" || mode == "both")
                row["wikiRecords"] = addWikidata(book, wiki[k].toObject(), entities);
            book.aliases.removeDuplicates();
            row[mode + "Aliases"] = QJsonArray::fromStringList(book.aliases);
            QJsonObject hits, matchedLanguages;
            auto candidates = expanded[k].toArray();
            for (QJsonValue ref : pool[0][k].toArray()) {
                auto id = ref.toString();
                auto data = pool[1][id].toObject();
                if (data.isEmpty())
                    qFatal("Missing candidate %s", qPrintable(id));
                data["id"] = id;
                data["language"] = languages[id];
                candidates.append(data);
            }
            for (QJsonValue item : candidates) {
                auto id = item["id"].toString();
                if (id.isEmpty())
                    qFatal("Missing candidate %s", qPrintable(id));
                if (item["rec"].toInt() < 1)
                    continue;
                Work audio;
                audio.title = item["t"].toString();
                for (QJsonValue name : item["names"].toArray())
                    audio.authors.append(name.toString());
                for (QJsonValue series : item["series"].toArray())
                    audio.series.append({series[0].toString(),series[1].toVariant().toString()});
                audio.descriptions = {item["desc"].toString(),extra[id]["text"].toString()};
                auto result = compare(book, audio);
                if (result != Match::None) {
                    hits[id] = reason(result);
                    matchedLanguages[id] = item["language"];
                }
            }
            row[mode] = hits;
            row[mode + "Languages"] = matchedLanguages;
        }
        output.append(row);
    }
    std::fputs(QJsonDocument(output).toJson().constData(), stdout);
}
