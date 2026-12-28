# Third-Party Software and Distribution Notes

## Colosseum licensing

Copyright (c) 2026 Hemanth Ganneni and contributors. Colosseum is distributed under the GNU General Public License, version 3 or any later version at your option (`GPL-3.0-or-later`), without warranty. See LICENSE for the full terms.

This is the default for original project material, including the desktop and Android apps, QML, native engines, integrated streaming server and build tools. When distributing binaries, provide the corresponding source, including required build scripts and modifications, as described in section 6 of the GPL. For downloads, place clear directions to the exact corresponding source alongside each binary.

### MIT terms and earlier code

The following original interface materials remain available under MIT for independent developers.

- Tankorent specifications in `docs/tankorent/` and site definitions in `server/tankorent-worker/sites/`.
- Tankoyomi manifests in `extensions/tankoyomi/manifest.json` and `extensions/tankoyomi-comics/manifest.json`, and add-on definitions in `server/tankoyomi-worker/src/addons/`.
- Universe format documentation in `docs/UNIVERSE_PAGE_LAW.md` and tool schemas in `tools/colosseum-harness/agent_bridge/tool-schemas.json`.

The application code that interprets these formats remains covered by the GPL. Separately hosted services under `server/` retain their existing terms (MIT for original project code), as does the archived `server/colosseum-server-v1/` snapshot. The GPL applies to the integrated application as a whole.

Previous MIT grants remain valid for the material they covered. Keep the following original notice with that code and the MIT materials above.

```text
MIT License

Copyright (c) 2026 Hemanth Ganneni

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

### Third-party material

Third-party libraries, vendored code, data, artwork, services and binaries retain their own terms. This notice grants no trademark rights.

This file is a practical inventory, not legal advice and not yet a complete binary-distribution compliance bundle.

## Principal components

### Harbor home-server integration

The native home-server integration in `native/homeserver/` and its focused
tests adapt the authentication, provider protocol, discovery, indexing,
matching, playback and progress behavior of Harbor's `src/lib/media-server/`
at commit `8a70ea3207c97e29cc5c735391977b417130d1c5`:
<https://github.com/Harborofficial/Harbor/tree/8a70ea3207c97e29cc5c735391977b417130d1c5>.
Colosseum's profile fencing, secure storage, installation identity and UI
integration are local adaptations. GPL Kodi add-ons were consulted for
behavior only; their code is not included or translated.

MIT License

Copyright (c) 2026 Harbor

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

### Project Nayuki QR Code generator

Feria generates page QR codes locally with the C++ library from
[Project Nayuki](https://www.nayuki.io/page/qr-code-generator-library),
[version 1.8.0](https://github.com/nayuki/QR-Code-generator/tree/720f62bddb7226106071d4728c292cb1df519ceb/cpp).
The files under `native/third_party/qrcodegen/` have trailing whitespace
removed and retain their original MIT notices.

```
Copyright (c) Project Nayuki. (MIT License)
https://www.nayuki.io/page/qr-code-generator-library

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:
- The above copyright notice and this permission notice shall be included in
  all copies or substantial portions of the Software.
- The Software is provided "as is", without warranty of any kind, express or
  implied, including but not limited to the warranties of merchantability,
  fitness for a particular purpose and noninfringement. In no event shall the
  authors or copyright holders be liable for any claim, damages or other
  liability, whether in an action of contract, tort or otherwise, arising from,
  out of or in connection with the Software or the use or other dealings in the
  Software.
```

### RapidFuzz C++

Vault's manual video identity suggestions use the RapidFuzz C++ header under
`native/third_party/rapidfuzz/`. This is the supplied 3.3.5 source archive's
amalgamation. Its generator embeds a legacy 1.0.2 banner.

Copyright © 2020 Max Bachmann
Copyright © 2011 Adam Cohen

Permission is hereby granted, free of charge, to any person obtaining
a copy of this software and associated documentation files (the
"Software"), to deal in the Software without restriction, including
without limitation the rights to use, copy, modify, merge, publish,
distribute, sublicense, and/or sell copies of the Software, and to
permit persons to whom the Software is furnished to do so, subject to
the following conditions:

The above copyright notice and this permission notice shall be
included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE
LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION
OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION
WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

### Cinematic Reading page models

Cinematic Reading runs four models on the device. All four are licensed under the
[Apache License 2.0](https://www.apache.org/licenses/LICENSE-2.0).

- `panels.onnx`: [forkger/manga-panel-rfdetr](https://huggingface.co/forkger/manga-panel-rfdetr), built on
  Roboflow's RF-DETR. Modified: converted to 8-bit weights.
  Its notice (`native/comicreader/cinematic-NOTICE.txt`) must accompany it and ships as `cinematic/NOTICE.txt`.
- `bubbles.onnx`: `detector-v4-s_int8.onnx` from
  [ogkalu/comic-text-and-bubble-detector](https://huggingface.co/ogkalu/comic-text-and-bubble-detector). Unmodified.
- `words.onnx` and `words.txt`: `en_PP-OCRv5_mobile_rec` and its character list from
  [PaddleOCR](https://github.com/PaddlePaddle/PaddleOCR). Modified: converted to ONNX with 16-bit weights.
- `sounds.onnx`: Colosseum's own detector of drawn sound effects, trained from the pretrained
  `db_mobilenet_v3_large` text detector of [docTR](https://github.com/mindee/doctr). Modified: rebuilt,
  retrained and converted to ONNX with 16-bit weights.

### Other principal components

| Component | Licensing boundary |
|---|---|
| Qt 6, including Qt Quick, QML, WebEngine, WebChannel, SQL, Network, WebSockets, and Concurrent | Available under Qt's commercial or applicable open-source terms. Open-source distribution generally relies on LGPL components plus separately licensed third-party code. Preserve the license texts and satisfy the source, notice, replacement, and relinking obligations for the exact Qt build shipped. |
| MpvQt | LGPL-2.1-only OR LGPL-3.0-only. |
| mpv / libmpv | GPL-2.0-or-later by default. It is LGPL-2.1-or-later only when built with mpv's GPL-disabled build option. Every Colosseum release must identify which libmpv build it ships. |
| libtorrent-rasterbar | BSD-3-Clause. |
| Boost | Boost Software License 1.0. |
| OpenSSL | Governed by the license terms of the exact OpenSSL version distributed. |
| AndroidX Media3 1.11.0 (media3-exoplayer, media3-exoplayer-hls, media3-exoplayer-dash) | Apache-2.0. Preserve the upstream license and notices for the exact Media3 artifacts shipped in Android builds. |
| PDF.js | Apache-2.0. |
| Lucide icons | ISC; portions inherited from Feather remain under MIT. The vendored Lucide license file must remain with distributions. |
| FFmpeg (`ffmpeg`, `ffprobe`) | The Windows installer bundles a GPL build that runs as a separate program. Preserve its license and notices and provide the corresponding source. |
| External APIs, addons, indexers, scrapers, catalogs, and media | Independent services and content. They are not part of the Colosseum source and are not relicensed by this repository. |

## Extensions Chain Colosseum photograph

The Extensions Chain background at `assets/extensions/colosseum-night-cc0-1920x1080.jpg`
is a center-cropped and downscaled derivative of **“Colosseo, Rome at night4.jpg”**
by Ali Sabbagh, published on Wikimedia Commons under **CC0 1.0 Universal**.
CC0 does not require attribution; this notice preserves provenance for the bundled artwork.

## VidKing hosted playback (Theatre extension)

VidKing is an external hosted web player. Colosseum integrates it as an enabled-by-default,
removable Theatre extension that loads VidKing's documented iframe inside a restricted,
off-the-record Qt WebEngine surface. Colosseum does not bundle VidKing, proxy its traffic,
or extract media URLs; it only embeds VidKing's player page and forwards a small sanitized
event set over a least-privilege WebChannel bridge.

- **Identity is keyless.** Playback identity comes from Cinemeta's `moviedb_id` (TMDB ID).
  Colosseum sends no TMDB API token, key, login, or account credential to VidKing.
- **Documented interface only.** Colosseum uses VidKing's documented `/embed/movie/<tmdb>`
  and `/embed/tv/<tmdb>/<season>/<episode>` routes. No HLS/MP4 stream URLs are extracted or
  exposed.
- **Availability is VidKing's responsibility.** Source availability is checked only when the
  surface is opened; an honest unavailable panel is shown when VidKing cannot start a source.

### Observed third-party hosts

The following hosts were observed to be contactable by VidKing's hosted surface, derived from
VidKing's own production embed markup and JavaScript bundles (captured 2026-08-02). This list
is the empirical answer to "what would a network allowlist have to permit for VidKing," not a
policy recommendation. Live CDP/net-log capture of cross-origin iframe traffic is limited in
QtWebEngine 6.11, so the set was derived from VidKing's own code bundles.

| Host | Role |
|---|---|
| `www.vidking.net` | Player host: embed page and JS/CSS asset bundles |
| `users.videasy.to` | User/analytics backend (`/api/script.js`) |
| `subs.videasy.to` | Subtitle track delivery |
| `db.speedracelight.com` | VidKing source/provider database lookup |
| `api.speedracelight.com` | VidKing source/provider API |
| `image.tmdb.org` | Poster/backdrop imagery (TMDB images) |
| `time.akamai.com` | Clock synchronization (Akamai time service) |

Schema/namespace identifiers (`www.w3.org`, `www.smpte-ra.org`, `dashif.org`, `aomedia.org`,
`dolby.com`, `dts.com`) appear in VidKing's bundles as XML/SVG/codec identifier strings, not
runtime network calls. The local Colosseum wrapper (`qrc:/hostedplayer/host.html`) itself
contacts no third-party host — it loads only the bundled `qwebchannel.js` and `host.js`.

VidKing's terms, availability, and the legality of accessing any specific source through it
remain VidKing's and the user's responsibility.

## KDE Plasma wallpapers (Cold Ripple and the retired picker shelf)

Cold Ripple remains the default wallpaper (`assets/wallpaper/cold-ripple.jpg`). The retired
KDE Plasma picker shelf streamed these wallpapers from upstream via the wsrv.nl proxy over
the jsDelivr CDN. Source: <https://github.com/KDE/plasma-workspace-wallpapers>.

Each is licensed **Creative Commons Attribution-ShareAlike 4.0 (CC-BY-SA-4.0)** or the
**GNU Lesser General Public License v3 (LGPLv3)**, as noted. Full licence texts:
- CC-BY-SA-4.0: <https://creativecommons.org/licenses/by-sa/4.0/>
- LGPL-3.0: <https://www.gnu.org/licenses/lgpl-3.0.html>

| Wallpaper | Artist | Licence | Modified |
|---|---|---|---|
| Cascade | Ken Vermette | LGPLv3 | No |
| Flow | Sandra Smukaste | CC-BY-SA-4.0 | No |
| Kay | ruvkr | CC-BY-SA-4.0 | No |
| Shell | Lucas Andrade | CC-BY-SA-4.0 | No |
| Volna | Nikita Babin | CC-BY-SA-4.0 | No |
| Nexus | Krystian Zajdel | CC-BY-SA-4.0 | No |
| Opal | Ken Vermette | LGPLv3 | No |
| Cold Ripple | Risto Saukonpää | LGPLv3 | No |
| Elarun | Nuno Pinheiro | LGPLv3 | No |
| Ice Cold | Santiago Cézar | CC-BY-SA-4.0 | No |
| Pastel Hills | Lionel | LGPLv3 | No |
| Honeywave | Ken Vermette | CC-BY-SA-4.0 | No |
| Kokkini | Ken Vermette | LGPLv3 | No |

"Modified: No" means Colosseum applies these as artwork without altering the images. If a
wallpaper is ever adapted, its adaptation must remain under the same licence (the ShareAlike
term applies to the image, not to Colosseum's own code).

## Retired ported QML wallpaper scenes

| Scene | Ported from | Upstream licence |
|---|---|---|
| AuroraFlow (`qml/wallpapers/AuroraFlow.qml`) | VicenteMcMahon/kde-plasma-gradient-wallpaper (<https://github.com/VicenteMcMahon/kde-plasma-gradient-wallpaper>) | LGPL-2.1-or-later |

AuroraFlow was adapted from a KDE Plasma wallpaper plugin for a plain Qt6 build
(KDE-specific APIs removed). Its former QML scene carried the LGPL-2.1-or-later licence
and an SPDX header recording the provenance.

## Windows release gate

Before publishing an installer or portable package:

1. Identify the exact libmpv build and its linked dependencies. Verify GPLv3 compatibility and provide the matching notices and corresponding source.
2. Keep Qt dynamically linked and include the required Qt and third-party license notices, source offer or corresponding-source delivery, and replacement/relinking instructions for the exact libraries shipped.
3. Include the license texts and copyright notices for every bundled DLL, executable, JavaScript library, font, icon set, and dataset.
4. The Windows installer bundles a GPL build of FFmpeg as separate programs. Include its GPL materials and corresponding source.
5. Generate a release-specific software bill of materials so the installer describes what it actually contains rather than what the development machine happens to contain.

Adding or removing a dependency can change these obligations. Review this inventory whenever the packaged runtime changes.

## Nuvio plugin worker

The Windows and Linux Nuvio worker embeds [QuickJS-NG 0.18.0](https://github.com/quickjs-ng/quickjs/tree/v0.18.0)
(MIT). Its JavaScript bundle includes Cheerio without Node native APIs, CryptoJS,
WHATWG URL and browser polyfills. Exact versions and license notices are in
`native/nuvio/vendor` and are distributed with the desktop package under
`licenses/Nuvio`. Users supply their own repository URLs and plugin scripts.

This product uses the TMDB API but is not endorsed or certified by TMDB.
[TMDB API attribution](https://developer.themoviedb.org/docs/faq)

## Nuvio Engine (Android and Android TV streaming)

The Android and Android TV apps include [Nuvio Engine](https://github.com/NuvioMedia/nuvio-engine)
as `libnuvio_engine.so`, which streams torrents for playback. It is licensed under
GPL-3.0-or-later. The Windows, Linux and macOS apps do not include it.

- Version: v0.1.5, commit [`99a18601fa12858cc8c62576dc72b87edbd81b9a`](https://github.com/NuvioMedia/nuvio-engine/tree/99a18601fa12858cc8c62576dc72b87edbd81b9a).
- Modified by Colosseum. Our changes are in `native/third_party/nuvio-engine/patches/`
  and described in `native/third_party/nuvio-engine/SOURCE_MANIFEST.md`.
- Build script: `scripts/android/prepare_nuvio_engine.py`.
- License: `native/third_party/nuvio-engine/LICENSE`. Notices for the libraries it
  contains, including libtorrent: `native/third_party/nuvio-engine/THIRD_PARTY_NOTICES.md`.

For the source that matches a published app, open these paths at that release's tag.

## Home server service marks

Jellyfin, Emby and Plex SVG paths come from Simple Icons 16.37.0 (CC0-1.0 repository),
with their listed brand colors. Trademark rights remain with their owners; source
links and brand guidelines are recorded in `assets/icons/servers/SOURCE.md`.
Plex and the Plex logo are trademarks of Plex and used under a license.

## Harbor stream parser, trust filter and scoring

`native/stream/` adapts behavior from Harbor commit
`431c447977f8bc422d49ede47ad9b2681edb1649` (`harbor-core/src/`).
Debrid/Easynews and browser-player-specific scoring are intentionally excluded.

MIT License

Copyright (c) 2026 Harbor

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

## Tankoban 2 source-selection safeguards

Batch, dual-audio and show-identity safeguards are adapted from Tankoban 2
commit `d6d804d6ce899c2c4aef37a2345e4d67de970acc`. The primary pick
targets 1080p with 720p then 4K fallback, rather than its 1080p-only rule.

MIT License

Copyright (c) 2026 Hemanth (kingoftheseas56)

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

## Feria tracker baseline

HaGeZi Multi LIGHT wildcard-domain list (GPL-3.0), copyright HaGeZi and contributors. See [source, attribution, version and license](native/feria/tracker-baseline/README.md) and [GPL license text](native/feria/tracker-baseline/LICENSE.txt).
