#pragma once
namespace {
const QString id = "tt123:1:2";
const QByteArray sample = "abc";
const QString digest = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad";
const QVariantMap metadata{{"durationMs", 60000}};

bool write(const QString &path, const QByteArray &data)
{
    QFile f(path);
    return f.open(QIODevice::WriteOnly) && f.write(data) == data.size();
}

QJsonObject sheet()
{
    return QJsonDocument::fromJson(R"({
        "version":1, "mediaId":"tt123:1:2", "durationMs":60000,
        "fileSha256":"ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
        "cues":[
          {"startMs":1000,"endMs":5000,"revealMs":1500,"text":"Built on a soundstage.",
           "source":"Production notes","sourceUrl":"https://example.org/notes",
           "track":{"title":"Fictional cue","artist":"Studio band","vinylId":"track-id"},
           "cast":[{"name":"Example actor","portrait":"https://example.org/pixel"}]},
          {"startMs":1000,"endMs":5000,"text":"No attribution"},
          {"startMs":1000,"endMs":5000,"text":"Marked spoiler","source":"Script","spoiler":true},
          {"startMs":1000,"endMs":5000,"text":"Invalid gate","source":"Script","revealMs":"bad"},
          {"startMs":6000,"endMs":7000,"text":"Later scene","source":"Commentary",
           "sourceUrl":"file:///private"},
          {"startMs":6000,"endMs":70000,"text":"Past the end","source":"Commentary"}
        ]
    })").object();
}

QVariantMap payload(const QSignalSpy &spy)
{
    return spy.last().at(2).toMap();
}

QVariantList facts(const QSignalSpy &spy)
{
    return payload(spy).value("facts").toList();
}
}
