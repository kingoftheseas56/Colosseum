# Colosseum 1.7 performance design

## Experience

Returning users can act as soon as their profile is safe and their first destination is usable. Opening a World takes priority over preparing others. Back and switching Worlds preserve the user's place. Motion keeps the existing artwork, detailed shelves, spines, typography and layout. Playback, reading, downloads and saved progress remain dependable.

## Approaches

- Progressive entry was selected over an immediately exposed empty shell or waiting for complete artwork. Keep the existing splash only while essential local work needs it. No mandatory cinematic duration.
- Adaptive retention was selected over unloading on every departure or keeping every visual tree indefinitely. Reuse is valuable for rapid returns. Preserve state separately so reconstruction remains possible under pressure.
- Keep the visual result stable. Prefer caching, scheduling and invisible effect optimizations over simpler replacement widgets. Target 60 fps with higher native rates allowed. Avoid introducing a 60 fps cap.
- Throttle competing background work only when it threatens interaction. Full-speed background work can starve input, while permanent throttles penalize idle time.

## Delivery order and boundaries

### 1. Useful launch

In Main.qml and BootSplash.qml, separate the reveal decision from Theatre catalogue and cross-World image completion. Prepare the active destination during startup. On desktop Home, replace the fixed post-reveal widget delay with readiness of the selected local scene. Require actual usable controls, nonzero geometry and initial content or a stable local fallback. An outer visible flag alone is insufficient. Handle absent cache, loader failure and stalled providers without indefinite splash, empty centre or a shifting layout. Keep the Continue reservation stable and secondary work staggered. Reveal once and respect reduced motion. A World selection immediately supersedes optional Home work.

Keep profile isolation, onboarding, update and integrity checks intact. Never reveal another profile's content. First-run and recovery flows can expose their own actionable screen. Preserve phone and direct-entry routing without a desktop Home prerequisite. Separate timing for native setup, QML load, first swap, accepted input and meaningful content. Do not remove integrity checks to reach a target.

### 2. Continuity and retention

Keep the current visited-World loaders and lifecycle signals. Capture the current route, filter, stable content anchor, offset and focus before hiding, including immersive title routes. Restore after the matching model and viewport are valid. Avoid overriding newer input. On model changes use a surviving neighbour or valid clamped offset. Discard incompatible state on profile changes. Preserve explicit resets. Test Theatre switching Worlds and Tankoban Reading Room Back alongside Theatre and Biblio title returns.

Keep canonical state in existing owners. Under measured pressure, shed unused speculative data and rebuildable resources first, then inactive visual trees with proven restoration. Protect active sessions and writes. No arbitrary process memory ceiling or blanket eviction. Require evidence of pressure and a passing restore test before enabling eviction for a route.

### 3. Foreground priority and motion

Stop admitting optional hidden Vinyl Home chart work. Separate World Map navigation from unrelated picker enrichment. Preserve active playback, explicit requests and shared cache consumers. Invalidate stale presentation results and resume pending relevant work fairly without duplicates. Back off scans and downloads only during contention, safely resume automatically and preserve progress. Avoid interfering with streaming or integrity checks.

Profile the first Hall scroll via direct Home, Home through World Map and Vinyl through World Map. Isolate late frame starts from synchronization and rendering cost. Compare scheduling changes independently from visual work. Route correlation alone cannot identify the responsible service. Keep detailed assets visible during motion. Reject visible quality changes, flashes, focus loss or new first-use stalls.

## Acceptance

Windows and Android are both performance targets. Start with Windows and establish a separate physical Android baseline before tuning the phone path. Demonstrate gains against each platform's own baseline on affected journeys, including direct World entry on Android. Record device refresh, thermal state, memory pressure and power conditions. Leave Android acceptance open if hardware is unavailable. Preserve ongoing portrait work. Check other desktops for compatibility and report any missing coverage.

Compare the candidate against its unchanged base on the same device, release configuration, profile and cache conditions. Separate fresh and returning runs. Use repeated paired trials with raw timings, medians and worst observations. Record instrumentation and network conditions. Count remote completion separately. A faster splash with slower first use fails.

Returning Windows reference targets are launch to usable local interface within 3 seconds, input acknowledgment within 100 ms, first locally available World content within 1 second and retained returns within 200 ms. Measure from process start or actual input as applicable. Validate with working navigation, loaded geometry and appropriate content. Never count an empty placeholder as loaded content. Treat these as engineering targets to validate. Report misses and variability.

Measure active motion against display cadence, aiming for 16.7 ms at 60 Hz. Inspect slow intervals and reject reproducible stalls above 100 ms. Repeat matched first and subsequent Hall gestures. Check visual fidelity at rest and in motion. Confirm position and focus on all supported test routes, including reconstruction. Repeat equivalent journeys and compare settled memory, handles and idle CPU. Investigate sustained growth before attributing leaks.

Check offline, slow artwork, cold cache, returning local and populated profiles, profile switches, cancellation, rapid departure, ongoing playback and background work. Verify Android independently before claiming mobile results. Separate engineering measurements from human visual and smoke acceptance.

## Scope

Deliver independently verifiable slices beginning with startup. Use existing native and QML owners. Exact scheduling, thresholds, instrumentation, tests and commit grouping belong to engineering. No redesign, player replacement, new state store, provider overhaul or release authorization. Broader changes require demonstrated need and a separate product decision if scope changes materially.
