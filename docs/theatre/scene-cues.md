# Theatre scene cues

On the desktop mpv player, open **Scene details** from the information button
beside the title or from the right-click menu. The popover follows the playback
position. **Cast** shows portraits, **Details** includes credits and trivia,
and **Chapters** lists jump points when the video supplies them. The scrub
bar keeps chapter names in its hover preview.

Opening the panel requests public cast by catalogue ID. Episodes use
[TVmaze credits](https://www.tvmaze.com/api). Movies can use TMDB with
`COLOSSEUM_TMDB_READ_TOKEN`. Without a token, Theatre looks up a movie by
IMDb ID in Cinemeta and searches TVmaze for up to six public cast names.
Only a single exact name match with a trusted image can supply a portrait.
Those portraits are for display only. An actor can share a name with another person.

**Identify cast** starts optional local frame comparisons for supported
title-linked galleries. Matches are estimates. Theatre skips known animation
and never uploads frames. Closing the panel stops matching.

A song appears only for a timed cue or a saved match at this position.
Select the song to open Vinyl. Seeking clears the old cue. No soundtrack
search runs on a miss.

For a recognised local video, a strong Vinyl library match (score at least
0.90) can reappear within two seconds of the sampled position. The profile
cache keeps up to 128 observations per edition and internal audio track.
Each observation contains only the time, song title and artist. The cache key
hashes the media ID, source, duration, audio track, file size, modification time
and sample digest described below. Streams and manually chosen music files
do not create observations. An explicit timed cue takes priority on replay.

## Local recognition setup

For the optional portrait matcher, configure CMake with
`-DCOLOSSEUM_SCENE_RECOGNITION=ON` and an OpenCV 4.8 or later SDK with
core, imgproc, objdetect and dnn. Make its runtime libraries available
beside the executable or on the process library path. The matcher looks
for `face_detection_yunet_2023mar.onnx` and `face_recognition_sface_2021dec.onnx`
in `scene-models` beside the executable, or in the directory named by
`COLOSSEUM_SCENE_MODEL_DIR`. Models and credentials are not part of this
source tree. FFmpeg is discovered beside the app, in its `tools` subdirectory
or on PATH.

## Writing a cue sheet

Theatre uses the current catalogue entry for title credits and release dates. A
local UTF-8 JSON file can add facts, people or music at specific moments. Only
use notes you trust. Theatre checks attribution and timing, but cannot check the
truth of the text or detect spoilers in unmarked prose.

For a local video called `Example.mkv`, save `Example.mkv.scene.json` beside it
and reopen the video. Use the player's exact media ID, including season and
episode, and its duration in milliseconds. Replace the example values below
with your own. The sample illustrates a fictional production.

```json
{
  "version": 1,
  "mediaId": "tt123:1:2",
  "durationMs": 60000,
  "fileSha256": "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
  "cues": [
    {
      "startMs": 1000,
      "revealMs": 1500,
      "endMs": 5000,
      "text": "The station was built on a soundstage.",
      "source": "Production diary, page 7",
      "cast": [{"id": "actor-1", "name": "Example actor", "character": "Porter"}],
      "track": {"title": "Station cue", "artist": "Studio band"}
    }
  ]
}
```

Generate `fileSha256` locally with Python. This samples the first and last
64 KiB, or the entire file up to 128 KiB. The sample helps distinguish cuts
without hashing a whole movie. Different edits with identical samples and
durations can still collide.

```python
import hashlib
from pathlib import Path

video = Path("Example.mkv")
with video.open("rb") as stream:
    if video.stat().st_size <= 131072:
        data = stream.read()
    else:
        data = stream.read(65536)
        stream.seek(-65536, 2)
        data += stream.read(65536)
print(hashlib.sha256(data).hexdigest())
```

Each cue needs a `source` and at least one of `text`, `cast` or `track`.
An optional `sourceUrl` must use HTTPS. Tracks need both title and artist and
may include `album`, `recordingId` and `vinylId`. Cast entries need a name.
The reader ignores remote portrait links. A cue becomes visible at `startMs`
or a later `revealMs` and disappears at `endMs`. The same rule applies after
seeking. Marking a cue `"spoiler": true` hides it entirely. Keep sheets within
512 KiB, 1024 cues and 24 hours. Known durations must match within 500 ms.

Use a timed cue with attributed text for a specific sceneâ€™s filming location
or production trivia. For title-wide notes, add a top-level `titleFacts` array
of objects with `text`, `source`, optional `sourceUrl` and an explicit
`"spoiler": false`. Omit timing fields from these entries. Theatre keeps them
separate from scene matches.

For HTTP(S) streams, place the file in the application's data directory under
`scene-cues/<id digest>.json`. The filename digest is lowercase hexadecimal
SHA-256 of the exact UTF-8 media ID. Replace `fileSha256` with `sourceSha256`,
the same digest of the exact playback URL. Keep private URLs out of the sheet.
The player must know the stream duration. A changed URL requires a new digest,
and a server replacing media at an unchanged URL with the same duration cannot
be detected. Cue lookup does not request any remote data.
