"""Report finished download sizes against the last audited public release."""

import argparse
import os
from pathlib import Path

# Exact GitHub release asset lengths, in bytes. Refresh together after a release,
# never from unreviewed CI output. Compare like-for-like single-platform downloads.
RELEASE = "1.9.0"
BASELINES = {
    "windows": (".exe", 312_103_438),
    "macos": (".dmg", 297_736_223),
    "deb": (".deb", 313_812_380),
    "appimage": (".appimage", 384_567_800),
    "android": (".apk", 149_645_523),
}


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("platform", choices=BASELINES)
    parser.add_argument("package", type=Path)
    args = parser.parse_args(argv)
    suffix, baseline = BASELINES[args.platform]
    path = args.package
    if path.suffix.lower() != suffix or not path.is_file() or not path.stat().st_size:
        parser.error(f"Expected one nonempty {suffix} package, got {path}")
    size = path.stat().st_size
    delta = size - baseline
    message = (f"{args.platform} download is {size:,} bytes "
               f"({delta:+,} bytes, {100 * delta / baseline:+.2f}% vs "
               f"v{RELEASE} at {baseline:,} bytes)")
    print(message)
    # Growth merits investigation. A security fix can legitimately increase size.
    if delta > 0 and os.environ.get("GITHUB_ACTIONS") == "true":
        print("::warning title=Package size increased::" + message.replace("%", "%25"))
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as stream:
            stream.write(f"\n**Package size** | {message}\n")


if __name__ == "__main__":
    main()
