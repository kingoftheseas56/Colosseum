// Verify Reader2Bridge progress stores and durable book keys.
#include "reader2/Reader2Bridge.h"
#include "reader/BookStores.h"

#include <QByteArray>
#include <QCoreApplication>
#include <QFile>
#include <QJsonObject>
#include <QMetaMethod>
#include <QMetaObject>
#include <QStandardPaths>
#include <QString>
#include <QTemporaryDir>

#include <cstdio>

int main(int argc, char** argv)
{
    QCoreApplication app(argc, argv);
    QStandardPaths::setTestModeEnabled(true);

    int fails = 0;
    auto check = [&](bool ok, const char* what) {
        if (!ok) { std::printf("FAIL %s\n", what); ++fails; }
        else       std::printf("ok   %s\n", what);
    };

    Reader2Bridge bridge;

    // (b) progress store roundtrip (delegates to BookStores — same file as old bridge)
    QJsonObject p{{"cfi", "epubcfi(/6/4!/4/2)"}, {"percent", 42}};
    bridge.progressSave(QStringLiteral("bk1"), p);
    const QJsonObject got = bridge.progressGet(QStringLiteral("bk1"));
    check(got.value("cfi").toString() == QStringLiteral("epubcfi(/6/4!/4/2)"), "progress cfi roundtrip");
    check(got.value("percent").toInt() == 42, "progress percent roundtrip");

    // (d) bookKey — the zero-migration store key. It must (1) delegate to the ONE
    //     shared derivation BookStores::keyFor (so old + fresh readers can never drift),
    //     and (2) equal a KNOWN-GOOD fingerprint for a fixed path (a hardcoded expected
    //     value, not a recomputation — that's what catches a formula change, whereas a
    //     recompute-here would be a tautology that drifts in lockstep).
    const QString p1 = QStringLiteral("C:/x/y.epub");
    const QString p2 = QStringLiteral("C:/Users/TestUser/Desktop/book with spaces.epub");
    check(bridge.bookKey(p1) == BookStores::keyFor(p1), "bookKey delegates to BookStores::keyFor (p1)");
    check(bridge.bookKey(p2) == BookStores::keyFor(p2), "bookKey delegates to BookStores::keyFor (p2)");
    // Known-good: SHA1[:20] of the UTF-8 bytes of "C:/x/y.epub" (drift tripwire).
    check(bridge.bookKey(p1) == QStringLiteral("c6c28cd2ca56ec13e016"),
          "bookKey matches known-good SHA1[:20] for C:/x/y.epub");
    check(bridge.bookKey(p1).size() == 20, "bookKey is 20 hex chars");
    // Native separators normalize to the SAME key (keyFor does QDir::fromNativeSeparators).
    check(bridge.bookKey(QStringLiteral("C:\\x\\y.epub")) == bridge.bookKey(p1),
          "bookKey normalizes backslashes to forward slashes");
    const QString linuxLiteral = QStringLiteral("/home/test/Books/literal\\name.epub");
    const QString linuxSlash = QStringLiteral("/home/test/Books/literal/name.epub");
    check(bridge.bookKey(linuxLiteral) == QStringLiteral("73596b72159b8cc0ffa3"),
          "bookKey preserves literal backslash in non-Windows Linux path");
    check(bridge.bookKey(linuxSlash) == QStringLiteral("94a6376b60d41dbb4f45"),
          "bookKey leaves normal Linux path fingerprint stable");
    check(bridge.bookKey(linuxLiteral) != bridge.bookKey(linuxSlash),
          "bookKey does not globally rewrite Linux filename backslashes");
    check(bridge.bookKey(QStringLiteral("\\\\server\\share\\book.epub"))
              == bridge.bookKey(QStringLiteral("//server/share/book.epub")),
          "bookKey normalizes Windows UNC backslashes");

    std::printf(fails ? "VERDICT: FAIL\n" : "VERDICT: PASS\n");
    return fails ? 1 : 0;
}
