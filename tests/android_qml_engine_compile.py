#!/usr/bin/env python3
"""Compile the packaged Main graph with the real Qt engine and Android selectors.

This is a QML compile regression, not a native-app runtime/first-frame test. Only
PlayerItem, SeekThumbnailer, ActivityPlaybackTracker and the four Colosseum.Vinyl types
(native registrations; Vinyl's are mirrored from its headers) are mocked; no
shipping QML is replaced. Use emulator_smoke.sh for full application proof.

Usage: python3 tests/android_qml_engine_compile.py --qt-root QT_HOST_KIT --qml-root PACKAGED_QML
"""
import argparse
import os
import re
from pathlib import Path
import shlex
import shutil
import subprocess
import tempfile

PROBE = r'''
#include <QGuiApplication>
#include <QQmlEngine>
#include <QQmlComponent>
#include <QQmlFileSelector>
#include <QDebug>
#include <cstdio>
int main(int argc, char **argv) {
    QGuiApplication app(argc, argv);
    QQmlEngine engine;
    QQmlFileSelector selector(&engine);
    selector.setExtraSelectors({"android"});
    const QString mocks = QString::fromLocal8Bit(argv[1]);
    qmlRegisterType(QUrl::fromLocalFile(mocks + "/PlayerItem.qml"),
                    "Colosseum.Player", 1, 0, "PlayerItem");
    qmlRegisterType(QUrl::fromLocalFile(mocks + "/ActivityPlaybackTracker.qml"),
                    "Colosseum.Activity", 1, 0, "ActivityPlaybackTracker");
    qmlRegisterType(QUrl::fromLocalFile(mocks + "/SeekThumbnailer.qml"),
                    "Colosseum.Player", 1, 0, "SeekThumbnailer");
    for (const char *name : {"VinylBackendSession", "VinylLyricsService",
                             "VinylGeniusService", "VinylRecommendationService"})
        qmlRegisterType(QUrl::fromLocalFile(mocks + "/" + name + ".qml"),
                        "Colosseum.Vinyl", 1, 0, name);
    int failed = 0;
    for (int i = 2; i < argc; ++i) {
        QQmlComponent component(&engine, QUrl::fromLocalFile(QString::fromLocal8Bit(argv[i])),
                                QQmlComponent::PreferSynchronous);
        if (!component.isReady()) {
            fprintf(stderr, "ANDROID_QML_COMPILE_FAILED %s %s\n", argv[i],
                    component.errorString().toUtf8().constData());
            ++failed;
        } else {
            fprintf(stdout, "ANDROID_QML_COMPILE_READY %s %s\n", qVersion(), argv[i]);
        }
    }
    fprintf(stdout, "ANDROID_QML_COMPILE_SUMMARY entries=%d failed=%d\n", argc - 2, failed);
    return failed ? 1 : 0;
}
'''
PLAYER = '''import QtQuick
Item {
    property real position: 0
    property real duration: 0
    property bool pause: true
    property real speed: 1
    property real volume: 100
    property bool mute: false
    property url currentUrl: ""
    property var chapters: []
    property real cacheBufferingState: 100
    property bool coreSeeking: false
    signal fileStarted()
    signal fileLoaded()
    signal playbackError(string code, string message)
    signal endFile(string reason)
    signal gifSaved(string path)
    signal gifFailed()
    signal trackListChanged()
}
'''

VINYL_TYPES = ("VinylBackendSession", "VinylLyricsService",
               "VinylGeniusService", "VinylRecommendationService")


def vinyl_mock(header: Path) -> str:
    """Mirror a native Vinyl type's QML surface (properties and signals) from its header."""
    text = header.read_text(encoding="utf-8")
    properties = re.findall(r"Q_PROPERTY\(\s*[^)]*?\b(\w+)\s+(?:READ|MEMBER)\b", text)
    lines = ["import QtQuick", "QtObject {"]
    lines += [f"    property var {name}" for name in dict.fromkeys(properties)]
    block = re.search(r"\bsignals:(.*?)(?:\n\s*(?:public|private|protected)\b|\n};)", text, re.S)
    for name in re.findall(r"void\s+(\w+)\s*\(", block.group(1) if block else ""):
        if not (name.endswith("Changed") and name[:-len("Changed")] in properties):
            lines.append(f"    signal {name}()")
    return "\n".join(lines + ["}", ""])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--qt-root", type=Path, required=True)
    parser.add_argument("--qml-root", type=Path, required=True)
    parser.add_argument("--entry", action="append", help="QML path relative to packaged root; repeatable")
    parser.add_argument("--loader-roots", action="store_true",
                        help="Also compile every existing literal QML URL named anywhere in the shipped tree")
    args = parser.parse_args()
    qt = args.qt_root.resolve()
    root = args.qml_root.resolve()
    entries = {root / name for name in (args.entry or ["Main.qml"])}
    if args.loader_roots:
        # Source URLs include deferred Loader pages, world registries and setSource
        # targets. Compilation alone of Main never visits these dynamic graphs.
        for source in root.rglob("*.qml"):
            for name in re.findall(r'["\']([^"\'\n]+\.qml)["\']', source.read_text(encoding="utf-8-sig")):
                target = (source.parent / name).resolve()
                if target.is_file() and target.is_relative_to(root):
                    entries.add(target)
    for entry in entries:
        if not entry.is_file():
            parser.error(f"missing packaged entrypoint: {entry}")
    env = dict(os.environ)
    env["PKG_CONFIG_PATH"] = str(qt / "lib/pkgconfig")
    env["QT_QPA_PLATFORM"] = "offscreen"
    # Never set GC/JIT overrides: compile the real graph under ordinary Qt policy.
    with tempfile.TemporaryDirectory(prefix="android-qml-engine-") as directory:
        work = Path(directory)
        (work / "probe.cpp").write_text(PROBE)
        (work / "PlayerItem.qml").write_text(PLAYER)
        (work / "ActivityPlaybackTracker.qml").write_text(
            "import QtQuick\nQtObject { property var sink: null; property int lifecycleScopeGeneration: 0 }\n")
        executable = work / ("probe.exe" if os.name == "nt" else "probe")
        if os.name == "nt":
            env["PATH"] = str(qt / "bin") + os.pathsep + env["PATH"]
            compiler = ["cl", "/nologo", "/std:c++20", "/Zc:__cplusplus", "/permissive-", "/EHsc", "/MD", str(work / "probe.cpp"),
                        "/Fe:" + str(executable), "/Fo:" + str(work / "probe.obj")]
            for module in ("", "QtCore", "QtGui", "QtQml", "QtQuick"):
                compiler.append("/I" + str(qt / "include" / module))
            compiler += ["/link", "/LIBPATH:" + str(qt / "lib"),
                         "Qt6Core.lib", "Qt6Gui.lib", "Qt6Qml.lib", "Qt6Quick.lib"]
            if shutil.which("cl"):
                command = compiler
            else:
                vswhere = Path(os.environ["ProgramFiles(x86)"]) / "Microsoft Visual Studio/Installer/vswhere.exe"
                installation = subprocess.check_output([str(vswhere), "-latest", "-products", "*",
                    "-requires", "Microsoft.VisualStudio.Component.VC.Tools.x86.x64", "-property", "installationPath"],
                    text=True).strip()
                vcvars = Path(installation) / "VC/Auxiliary/Build/vcvars64.bat"
                if not vcvars.is_file():
                    parser.error("MSVC compiler environment or installed vcvars64.bat required")
                script = work / "build-probe.cmd"
                script.write_text('@echo off\ncall "' + str(vcvars) + '" >nul\n'
                    'if errorlevel 1 exit /b %errorlevel%\n' + subprocess.list2cmdline(compiler) + '\n', encoding="utf-8")
                command = ["cmd", "/c", str(script)]
        else:
            flags = shlex.split(subprocess.check_output(
                ["pkg-config", "--cflags", "--libs", "Qt6Quick"], env=env, text=True))
            command = ["g++", "-std=c++20", "-fPIC", str(work / "probe.cpp"),
                       "-o", str(executable), *flags, f"-Wl,-rpath,{qt / 'lib'}"]
        print("BUILD:", shlex.join(command), flush=True)
        subprocess.run(command, env=env, check=True)
        native = Path(__file__).resolve().parents[1] / "native" / "vinyl"
        for name in VINYL_TYPES:
            (work / f"{name}.qml").write_text(vinyl_mock(native / f"{name}.h"))
        (work / "SeekThumbnailer.qml").write_text(
            "import QtQuick\nQtObject { signal thumbReady(real bucketSec, string imageUrl) }\n")
        command = [str(executable), str(work), *map(str, sorted(entries))]
        print("RUN:", executable, "entries=", len(entries), flush=True)
        return subprocess.run(command, env=env).returncode


if __name__ == "__main__":
    raise SystemExit(main())
