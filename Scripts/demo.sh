#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
jdkbin=
if [ -n "${JAVA8_HOME:-}" ]; then
    jdkbin=$JAVA8_HOME/bin/
fi
mkdir -p build/java
work=$(mktemp -d build/java/demo.XXXXXX)
trap 'rm -rf "$work"' EXIT
mkdir "$work/classes"
"${jdkbin}javac" -nowarn -Xlint:-options -encoding UTF-8 -source 1.3 -target 1.3 \
    -bootclasspath Resources/classlib.jar -extdirs "" -d "$work/classes" Tests/java/EmuluDemo.java
"${jdkbin}jar" cfm "$work/demo.jar" Tests/demo.mf -C "$work/classes" .
mv "$work/demo.jar" Resources/EmuluDemo.jar
