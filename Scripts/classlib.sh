#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
nano=Vendor/NanoJava
build=build/java
jdkbin=
if [ -n "${JAVA8_HOME:-}" ]; then
    jdkbin=$JAVA8_HOME/bin/
fi
javac=${jdkbin}javac
jar=${jdkbin}jar
mkdir -p "$build"
work=$(mktemp -d "$build/classlib.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir "$work/classes"
find "$nano/classlib/src" Vendor/MascotME/src -name '*.java' | LC_ALL=C sort > "$work/sources"
"$javac" -nowarn -Xlint:-options -encoding UTF-8 -source 1.3 -target 1.3 \
    -bootclasspath "$work/classes" -extdirs "" -d "$work/classes" @"$work/sources"
"$jar" cfM "$work/classlib.jar" -C "$work/classes" .
mv "$work/classlib.jar" Resources/classlib.jar
