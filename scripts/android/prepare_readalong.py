"""Stage an opt-in Android Read Along pack outside the checkout.

Pass the output directory to CMake as -DCOLOSSEUM_ANDROID_READALONG_DIR=...
The caller supplies the original CavaAlign v1 model separately.
"""
import argparse
from hashlib import sha256
from io import BytesIO
from pathlib import Path
from urllib.request import urlopen
from zipfile import ZipFile

MODEL = "79b0aeafd305ba663a399251e61b3f98be608f16edefa40b73b6e67eddc548be"
RUNTIME = "82048d1f462218adae4ba76477089ab0ba76093d84f733540066db1a8ba6b827"
URL = ("https://repo.maven.apache.org/maven2/com/microsoft/onnxruntime/"
       "onnxruntime-android/1.23.2/onnxruntime-android-1.23.2.aar")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("model", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--aar", type=Path, help="offline copy of ONNX Runtime Android 1.23.2")
    args = parser.parse_args()
    model = args.model.read_bytes()
    if sha256(model).hexdigest() != MODEL:
        parser.error("Expected CavaAlign v1")
    if args.aar:
        data = args.aar.read_bytes()
    else:
        with urlopen(URL, timeout=90) as source:
            data = source.read()
    if sha256(data).hexdigest() != RUNTIME:
        parser.error("Unexpected ONNX Runtime Android archive checksum")
    with ZipFile(BytesIO(data)) as archive:
        for name in ("headers/onnxruntime_c_api.h", "headers/onnxruntime_ep_c_api.h",
                     "jni/arm64-v8a/libonnxruntime.so", "jni/x86_64/libonnxruntime.so"):
            dest = args.output / name
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_bytes(archive.read(name))
    (args.output / "cavaalign.onnx").write_bytes(model)


if __name__ == "__main__":
    main()
