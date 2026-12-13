#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
if [ -n "${JAVA8_HOME:-}" ]; then
    export PATH="$JAVA8_HOME/bin:$PATH"
fi
make -C Vendor/NanoJava test

vm=Vendor/NanoJava/build/host/nanojava
classlib=Resources/classlib.jar
demo=Resources/EmuluDemo.jar
mkdir -p build
work=$(mktemp -d build/smoke.XXXXXX)
trap 'rm -rf "$work"' EXIT
mkdir "$work/rms"
cp "$demo" "$work/demo.jar"
printf '%s\n' 'MIDlet-Jar-URL: demo.jar' 'Emulu-Smoke: JAD loaded' > "$work/demo.jad"
"$vm" --classlib "$classlib" --data "$work/rms" --run-ms 1000 \
    --events 80:3:72:92,90:5:80:110,100:4:80:110,120:1:-5:0,175:2:-5:0,450:7:0:0,500:8:0:0,700:9:0:0 \
    --screenshot "$work/demo.ppm" --audio-out "$work/demo.wav" "$work/demo.jad" > "$work/first"
"$vm" --classlib "$classlib" --data "$work/rms" --run-ms 200 "$demo" > "$work/second"
grep -Fx 'EMULU START 1' "$work/first"
grep -Fx 'EMULU JAD loaded' "$work/first"
grep -Fx 'EMULU POINTER 72,92' "$work/first"
grep -Fx 'EMULU FIRE' "$work/first"
grep -Fx 'EMULU PAUSE' "$work/first"
grep -Fx 'EMULU RESUME' "$work/first"
grep -Fx 'EMULU STOP' "$work/first"
grep -Fx 'EMULU START 2' "$work/second"
python3 - "$work" <<'PY'
import sys
import wave
from pathlib import Path

root = Path(sys.argv[1])
with (root / "demo.ppm").open("rb") as frame:
    assert frame.readline().strip() == b"P6"
    assert frame.readline().strip() == b"240 320"
    assert frame.readline().strip() == b"255"
    pixels = frame.read()
    assert len(pixels) == 240 * 320 * 3
    assert bytes((16, 33, 41)) in pixels   # background
    assert bytes((99, 231, 198)) in pixels  # cursor
with wave.open(str(root / "demo.wav"), "rb") as audio:
    assert any(audio.readframes(audio.getnframes()))
PY
echo 'PASS Emulu demo JAD properties, graphics, touch, keys, audio, lifecycle and RMS persistence'

mkdir "$work/mascot"
javac -nowarn -Xlint:-options -encoding UTF-8 -source 1.3 -target 1.3 \
    -bootclasspath "$classlib" -extdirs "" -d "$work/mascot" Tests/java/MascotSmoke.java
python3 - "$work/mascot/model.mbac" <<'PY'
from pathlib import Path
from struct import pack
import sys

# MBAC v4, a green double-sided triangle with a single identity bone.
header = b"MB\x04\x00" + bytes((1, 1, 3, 1)) + pack("<9H", 3, 0, 0, 1, 1, 0, 1, 1, 1)
vertices = pack("<9h", -7, -6, 10, 7, -6, 10, 0, 7, 10)
normals = pack("<9h", 0, 0, 4096, 0, 0, 4096, 0, 0, 4096)
polygon = bytes((4, 2, 8, 0, 0, 0, 255, 0, 0x48, 0x02))
bone = pack("<Hh12h", 3, -1, 4096, 0, 0, 0, 0, 4096, 0, 0, 0, 0, 4096, 0)
Path(sys.argv[1]).write_bytes(header + vertices + normals + polygon + bone)
PY
printf '%s\n\n' 'MIDlet-1: Mascot smoke, , emulu.MascotSmoke' > "$work/mascot.mf"
jar cfm "$work/mascot.jar" "$work/mascot.mf" -C "$work/mascot" .
"$vm" --classlib "$classlib" --data "$work/rms" --run-ms 2000 "$work/mascot.jar" > "$work/mascot.out" ||
    { cat "$work/mascot.out"; exit 1; }
grep -Fx 'EMULU MASCOT OK' "$work/mascot.out" || { cat "$work/mascot.out"; exit 1; }
echo 'PASS Mascot Capsule MIDlet creation, MBAC resources, rendering, blending and clipping'

"${CC:-cc}" -std=c99 -IApp Tests/layout.c App/EMLayout.c -lm -o "$work/layout"
"$work/layout"

"${CC:-cc}" -std=c99 -IApp Tests/log-stream.c App/EMLogStream.c -o "$work/log-stream"
"$work/log-stream"

mkdir "$work/crash"
javac -nowarn -Xlint:-options -encoding UTF-8 -source 1.3 -target 1.3 \
    -bootclasspath "$classlib" -extdirs "" -d "$work/crash" Tests/java/CrashSmoke.java
printf '%s\n\n' 'MIDlet-1: Emulu crash smoke, , emulu.CrashSmoke' > "$work/crash.mf"
jar cfm "$work/crash.jar" "$work/crash.mf" -C "$work/crash" .
if "$vm" --classlib "$classlib" --data "$work/rms" --run-ms 2000 "$work/crash.jar" > "$work/crash.log" 2>&1; then
    cat "$work/crash.log"
    exit 1
fi
grep -Fx 'EMULU before VM crash' "$work/crash.log"
grep -Fx 'java.lang.IllegalStateException: Emulu crash test' "$work/crash.log"
grep -Fq 'emulu.CrashSmoke.fail' "$work/crash.log"
echo 'PASS Java failure produces console output and a stack trace'
