"""Exercise audiobook open and tracked HTTP reopen using the installed player."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from io import BytesIO
from pathlib import Path
import re
import subprocess
import tempfile
from threading import Thread
import wave

from smoke_installed_player import APP, clean_environment

DRIVER = r'''import QtQuick
import Colosseum.Player 1.0

Window {
    visible: true
    width: 320
    height: 180
    MpvItem {
        id: player
        anchors.fill: parent
        property int loads: 0
        property bool acknowledged: false
        onFileLoaded: ++loads
        onTrackedSeekReply: function(serial, success, generation, fence) {
            if (serial !== 42 || !success) Qt.exit(2)
            else acknowledged = true
        }
        onPlaybackError: function(code, message) {
            console.error(code, message)
            Qt.exit(3)
        }
    }
    Timer {
        interval: 100
        running: true
        repeat: true
        property int ticks: 0
        property bool requested: false
        onTriggered: {
            if (++ticks === 3) {
                console.log("library", player.getProperty("mpv-version"))
                player.setProperty("ao", "null")
                player.loadFile(Qt.application.arguments[2])
            }
            if (!requested && player.loads === 1 && player.position > 0 && player.duration > 15) {
                requested = true
                player.seekExactTracked(10, 42)
            }
            if (player.loads === 2 && player.acknowledged && player.position >= 9.9 && player.position < 11.5) {
                console.log("AUDIOBOOK_REOPEN_OK", player.loads, player.position)
                Qt.quit()
            } else if (ticks > 200) {
                console.error("Timed out", player.loads, player.position, player.duration)
                Qt.exit(4)
            }
        }
    }
}
'''


class Recording(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path != '/sample.wav?audiobook=1':
            return self.send_error(404)
        data = self.server.sample
        match = re.fullmatch(r'bytes=(\d+)-(\d*)', self.headers.get('Range', ''))
        start, end = 0, len(data) - 1
        if match:
            start = int(match[1])
            end = min(end, int(match[2] or end))
            if start > end:
                return self.send_error(416)
        self.server.requests += 1
        self.send_response(206 if match else 200)
        if match:
            self.send_header('Content-Range', f'bytes {start}-{end}/{len(data)}')
        self.send_header('Content-Type', 'audio/wav')
        self.send_header('Accept-Ranges', 'bytes')
        self.send_header('Content-Length', str(end - start + 1))
        self.end_headers()
        self.wfile.write(data[start:end + 1])


def main():
    buf = BytesIO()
    with wave.open(buf, 'wb') as wav:
        wav.setparams((1, 2, 8000, 0, 'NONE', ''))
        wav.writeframes(bytes(20 * 8000 * 2))
    with ThreadingHTTPServer(('127.0.0.1', 0), Recording) as server, tempfile.TemporaryDirectory() as tmp:
        server.sample = buf.getvalue()
        server.requests = 0
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            driver = Path(tmp) / 'AudioProof.qml'
            driver.write_text(DRIVER, encoding='utf-8')
            url = f'http://127.0.0.1:{server.server_port}/sample.wav?audiobook=1'
            run = subprocess.run([str(APP), str(driver), url], env=clean_environment(Path(tmp)),
                                 stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=45)
            print(run.stdout.decode('utf-8', errors='replace'))
            if run.returncode or b'AUDIOBOOK_REOPEN_OK' not in run.stdout or server.requests < 2:
                raise SystemExit(f'Audiobook failure, exit {run.returncode}, {server.requests} requests')
        finally:
            server.shutdown()


if __name__ == '__main__':
    main()
