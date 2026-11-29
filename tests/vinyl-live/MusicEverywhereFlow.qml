import QtQuick
import "../../qml"

// Run the production executable with a disposable profile and three local paths:
// this driver, first Vinyl song, second Vinyl song, Theatre movie.
Main {
    id: root

    property var session: null
    property var dock: null
    property var worlds: null
    property var bar: null
    property var audiobook: null
    property var keptPlayer: null
    property real keptPosition: 0
    property string keptOccurrence: ""
    property int emptyDockWidth: 0
    property int ticks: 0
    property int worldIndex: 0
    readonly property var otherWorlds: ["Theatre", "Biblio", "Tankoban", "Universes"]
    property string stage: "profile"
    onStageChanged: {
        ticks = 0;
        console.log("MUSIC_EVERYWHERE_STAGE", stage);
    }

    function find(item, name) {
        if (!item) return null;
        if (item.objectName === name) return item;
        for (const child of item.children || []) {
            const result = find(child, name);
            if (result) return result;
        }
        return null;
    }

    function check(condition, detail) {
        if (condition) return true;
        driver.stop();
        console.error("MUSIC_EVERYWHERE_FAIL", stage, detail);
        Qt.exit(12);
        return false;
    }

    function control(name) { return find(bar, name); }

    function openHud(focusReason) {
        return check(dock.vinylHudButton.activate(focusReason), "dock activation");
    }

    function rememberPlayback() {
        keptPlayer = session.player;
        keptPosition = session.position;
        keptOccurrence = session.queue[session.queueIndex].queueId;
    }

    function playbackRetained() {
        return session.loaded && session.paused && session.player === keptPlayer
            && session.queue[session.queueIndex].queueId === keptOccurrence
            && Math.abs(session.position - keptPosition) < 0.5;
    }

    Timer {
        id: driver
        interval: 100
        repeat: true
        running: true
        onTriggered: {
            if (!root.check(++root.ticks < 300, "timed out")) return;
            switch (root.stage) {
            case "profile":
                if (!root.visible || AccountController.busy) return;
                root.requestActivate();
                if (AccountController.onboardingRequired) {
                    AccountController.continueWithoutAccount();
                    return;
                }
                root.dock = root.find(root.contentItem, "colosseumTaskbar");
                root.worlds = root.find(root.contentItem, "shellWorldStack");
                if (!root.dock || !root.worlds || !root.dock.visible) return;
                if (!root.check(!root.dock.vinylHudAvailable && !root.dock.vinylHudButton.visible,
                                "empty dock hides music")) return;
                root.emptyDockWidth = root.dock.closedWidth;
                root.openWorld("Vinyl");
                root.stage = "vinyl";
                return;
            case "vinyl": {
                if (!root.vinylWorld) return;
                root.session = root.vinylWorld.session;
                const result = root.session.importFiles([Qt.application.arguments[2], Qt.application.arguments[3]]);
                if (!root.check(result.imported === 2 && root.session.library.length === 1,
                                "two songs imported: " + JSON.stringify(result))) return;
                root.session.openAlbum(root.session.library[0].payload.album.id);
                root.stage = "start";
                return;
            }
            case "start":
                if (root.session.browsing || !root.session.tracks.length) return;
                if (!root.check(root.session.tracks.length === 2, "both songs in the imported album")) return;
                root.session.playTrack(0);
                root.stage = "loaded";
                return;
            case "loaded":
                if (!root.session.loaded || root.session.position < 1) return;
                root.bar = root.find(root.vinylWorld, "vinylPlayerBar");
                if (!root.check(root.bar && root.dock.vinylHudButton.visible, "one bar in Vinyl")) return;
                root.openWorld(root.otherWorlds[0]);
                root.stage = "worlds";
                return;
            case "worlds": {
                const world = root.otherWorlds[root.worldIndex];
                const loader = root.find(root.worlds, "worldLoader_" + world);
                if (!loader || !loader.item || !loader.item.visible) return;
                if (!root.check(root.worlds.current === world && root.dock.vinylHudButton.visible,
                                "dock visible in " + world)) return;
                if (!root.check(root.dock.closedWidth === root.emptyDockWidth + 60, "one music dock slot in " + world)) return;
                if (!root.check(!root.vinylWorld.hudOpen, "music can play without the HUD in " + world)) return;
                if (++root.worldIndex < root.otherWorlds.length) {
                    root.openWorld(root.otherWorlds[root.worldIndex]);
                    return;
                }
                root.openWorld("Tankoban");
                if (!root.openHud(Qt.MouseFocusReason)) return;
                root.stage = "show";
                return;
            }
            case "show": {
                if (root.bar.dockProgress > 0.01) return;
                const shell = root.find(root.contentItem, "shellVinylHud");
                if (!root.check(root.bar === root.find(shell, "vinylPlayerBar") && root.bar.visible
                                && root.bar.slim && root.worlds.current === "Tankoban", "same slim bar over Tankoban")) return;
                if (!root.check(root.bar.x >= root.dock.leftEdge + root.dock.closedWidth,
                                "bar clears the dock")) return;
                if (!root.check(root.control("vinylBarPlay").enabled && root.control("vinylBarPrev").visible
                                && root.control("vinylBarNext").visible && root.control("vinylBarTitle").visible
                                && root.control("vinylBarSeek").visible && root.control("vinylBarMute").visible,
                                "slim transport, progress and volume visible")) return;
                if (!root.check(root.control("vinylBarMinimise").activate(Qt.MouseFocusReason), "minimise activation")) return;
                root.stage = "minimised";
                return;
            }
            case "minimised":
                if (root.bar.visible) return;
                if (!root.check(root.worlds.current === "Tankoban" && root.session.loaded && !root.session.paused,
                                "minimise keeps the same world and music playing")) return;
                if (!root.openHud(Qt.TabFocusReason)) return;
                root.stage = "keyboard";
                return;
            case "keyboard":
                if (root.bar.dockProgress > 0.01) return;
                if (!root.check(root.control("vinylBarPlay").activeFocus, "keyboard opens on Play")) return;
                root.handleEscape();
                if (!root.check(!root.vinylWorld.hudOpen && root.dock.vinylHudButton.activeFocus
                                && root.worlds.current === "Tankoban", "Escape closes HUD and focuses music dock")) return;
                if (!root.openHud(Qt.MouseFocusReason)) return;
                root.stage = "song";
                return;
            case "song":
                if (root.bar.dockProgress > 0.01) return;
                if (!root.check(root.control("vinylBarOpenSong").activate(Qt.MouseFocusReason), "cover activation")) return;
                if (!root.check(root.worlds.current === "Vinyl" && root.vinylWorld.page === "song"
                                && root.find(root.vinylWorld, "vinylPlayerBar") === root.bar,
                                "cover opens the playing song in Vinyl")) return;
                root.openWorld("Theatre");
                root.rememberPlayback();
                root.openLocalVideoSession({ id: "music-everywhere-fixture", title: "Fixture movie",
                    kind: "movie", path: Qt.application.arguments[4] });
                root.stage = "movie";
                return;
            case "movie": {
                const loader = root.find(root.contentItem, "playerPageLoader");
                const movie = loader && loader.item;
                if (!movie || !movie.playbackStarted) return;
                console.log("MUSIC_EVERYWHERE_MOVIE_PLAYING", movie.playbackPosition);
                if (!root.check(root.audioOwner === "theatre" && root.playbackRetained(),
                                "playing Theatre movie pauses Vinyl in place")) return;
                root.closePlayerSession();
                root.stage = "movie closed";
                return;
            }
            case "movie closed":
                if (!root.dock.visible || root.ticks < 5) return;
                if (!root.check(root.playbackRetained() && root.dock.vinylHudButton.visible,
                                "no auto-resume after Theatre, paused dock still present")) return;
                if (!root.vinylWorld.hudOpen && !root.openHud(Qt.MouseFocusReason)) return;
                root.stage = "resume";
                return;
            case "resume":
                if (root.bar.dockProgress > 0.01) return;
                if (!root.check(root.control("vinylBarPlay").activate(Qt.MouseFocusReason), "dock bar resume")) return;
                root.stage = "audiobook start";
                return;
            case "audiobook start":
                if (root.session.paused || root.session.position < root.keptPosition + 0.4) return;
                if (!root.check(root.audioOwner === "vinyl" && root.session.player === root.keptPlayer,
                                "explicit resume continues the same player and position")) return;
                root.openWorld("Biblio");
                root.rememberPlayback();
                root.audiobook = root.find(root.contentItem, "vinylHandoffAudiobook");
                if (!root.check(root.audiobook !== null, "shared Biblio audiobook session")) return;
                root.audiobook.files = [Qt.application.arguments[3]];
                root.audiobook.playIndex(0);
                root.stage = "audiobook";
                return;
            case "audiobook":
                if (root.audiobook.position < 0.25) return;
                if (!root.check(root.audioOwner === "audiobook" && root.playbackRetained()
                                && root.dock.vinylHudButton.visible && root.worlds.current === "Biblio",
                                "playing Biblio audiobook pauses Vinyl in place")) return;
                root.audiobook.stop();
                root.stage = "book stopped";
                return;
            case "book stopped":
                if (root.ticks < 5) return;
                if (!root.check(root.playbackRetained(), "no auto-resume after audiobook")) return;
                root.session.clearQueue();
                root.stage = "empty again";
                return;
            case "empty again":
                if (root.session.loaded) return;
                if (!root.check(!root.dock.vinylHudButton.visible && root.dock.closedWidth === root.emptyDockWidth,
                                "unload removes the dock slot")) return;
                driver.stop();
                console.log("MUSIC_EVERYWHERE_PASS");
                Qt.quit();
            }
        }
    }
}
