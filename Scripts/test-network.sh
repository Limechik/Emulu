#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
if [ -n "${JAVA8_HOME:-}" ]; then
    export PATH="$JAVA8_HOME/bin:$PATH"
fi
make -C Vendor/NanoJava host
mkdir -p build
work=$(mktemp -d build/network.XXXXXX)
trap 'rm -rf "$work"' EXIT
classlib=Resources/classlib.jar
javac -nowarn -Xlint:-options -encoding UTF-8 -source 1.3 -target 1.3 \
    -bootclasspath "$classlib" -extdirs "" -d "$work" Tests/java/NetworkSmoke.java
vm=Vendor/NanoJava/build/host/nanojava
"$vm" --classlib "$classlib" --run-ms 45000 -cp "$work" -main emulu.NetworkSmoke > "$work/log" ||
    { cat "$work/log"; exit 1; }
cat "$work/log"
grep -Fxq 'EMULU TCP OK' "$work/log"
grep -Fxq 'EMULU UDP OK' "$work/log"
grep -Fxq 'EMULU NETWORK CLOSE OK' "$work/log"
