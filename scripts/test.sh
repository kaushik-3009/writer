#!/bin/sh
# Compiles the app's sources (minus the @main entry point) with tests/*.swift and runs them headlessly.
set -e
cd "$(dirname "$0")/.."
OUT=.build/writer-tests
mkdir -p .build
SRCS=$(ls Sources/Writer/*.swift | grep -v "/App.swift$")
swiftc -O -module-name WriterTests -framework WebKit $SRCS tests/*.swift -o "$OUT"
"$OUT"
