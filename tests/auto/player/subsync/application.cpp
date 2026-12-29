// Run from repository root after applying the integration patch. Exercise
// PlayerPage functions in Qt with a test double for mpv and preference storage.
#include "subsync/ReferenceSync.h"
#include <QQmlComponent>
#include <QQmlEngine>
#include <QGuiApplication>
#include <QElapsedTimer>
#include <QTime>
#include <QFile>
#include <cassert>
#include <cstdio>

int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    qmlRegisterType<Colosseum::Player::ReferenceSync>("Colosseum.Player", 1, 0, "ReferenceSync");
    QFile file("qml/PlayerPage.qml");
    assert(file.open(QIODevice::ReadOnly));
    const auto page = file.readAll();
    auto block = [&](const char *start, const char *finish) {
        auto i = page.indexOf(start);
        auto j = page.indexOf(finish, i);
        assert(i >= 0 && j > i);
        return page.mid(i, j - i);
    };
    QQmlEngine engine;
    QQmlComponent component(&engine);
    component.setData(QByteArray(R"(
import QtQuick
import Colosseum.Player
Item {
    id: root
    property bool fileReady: true
    property bool subtitleDelayAvailable: true
    property bool seeking: false
    property real seekTargetSec: -1
    property var streamRouteRestoreSubtitle: ({delay:0.35})
    property real saved: -1
    property string ref
    property string ext
    function selectedSubtitleRow() { return {external:true} }
    function saveTrackPreference(pref) { saved = pref.subDelay }
    QtObject {
        id: mpv
        signal trackListChanged()
        signal fileStarted()
        signal endFile()
        property bool coreSeeking: false
        property real subDelay: 0.35
        property string subtitleTrack: "3"
        property string currentUrl: "movie"
    }
    function begin() { return previewSubtitleSync(ref, ext, "3") }
    function ready() { return !!subtitleSuggestion }
    function seek() { mpv.coreSeeking = true; mpv.coreSeeking = false }
    function replace() { mpv.subtitleTrack = "5" }
    function manual() { adjustSubtitleDelay(0.1) }
    function restored() { return mpv.subDelay === 0.35 && streamRouteRestoreSubtitle.delay === 0.35 }
)") + block("    function round2(", "\n")
    + "\n" + block("    property var subtitleSuggestion:", "    function resetSubtitleDelay")
    + "}\n", QUrl());
    std::unique_ptr<QObject> root(component.create());
    if (!root) qFatal("%s", qPrintable(component.errorString()));
    auto call = [&](const char *method) {
        QVariant result;
        assert(QMetaObject::invokeMethod(root.get(), method, Q_RETURN_ARG(QVariant, result)));
        return result.toBool();
    };
    for (int shift : {0, -1250}) {
        QString text;
        int t = 5000 + shift;
        for (int i = 0; i < 64; ++i) {
            t += 1900 + i * i * 71 % 2713;
            auto time = QTime(0, 0).addMSecs(t);
            text += time.toString("hh:mm:ss,zzz") + " --> "
                    + time.addMSecs(700).toString("hh:mm:ss,zzz") + "\nCue\n\n";
        }
        root->setProperty(shift ? "ext" : "ref", text);
    }
    auto preview = [&] {
        assert(call("begin"));
        QElapsedTimer timer;
        timer.start();
        while (!call("ready") && timer.elapsed() < 2000) app.processEvents();
        assert(call("ready"));
    };
    preview();
    assert(call("restored") && root->property("saved").toDouble() == -1);
    assert(call("applySubtitleSync") && root->property("saved").toDouble() == 1.25);
    assert(call("undoSubtitleSync") && call("restored"));
    assert(root->property("saved").toDouble() == 0.35);
    preview();
    call("seek");
    assert(!call("applySubtitleSync"));
    preview();
    assert(call("applySubtitleSync"));
    call("manual");
    assert(!call("undoSubtitleSync") && root->property("saved").toDouble() == 1.35);
    preview();
    call("replace");
    assert(!call("applySubtitleSync") && !call("begin"));
    puts("PASS PlayerPage QML double: preview, apply, persisted delay, undo, seek, manual override, track change");
}
