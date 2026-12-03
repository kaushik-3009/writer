#!/bin/sh
# Compiles the app's sources (minus the @main entry point) with tests/*.swift and runs them headlessly.
set -e
cd "$(dirname "$0")/.."
OUT=.build/writer-tests
mkdir -p .build
SRCS=$(ls Sources/Writer/*.swift | grep -v "/App.swift$")
swiftc -O -module-name WriterTests -framework WebKit $SRCS tests/*.swift -o "$OUT"
status=0
"$OUT" || status=$?
# Settings domains the migration test makes.
for d in writer-tests-migration-old writer-tests-migration-new; do
  defaults delete "$d" >/dev/null 2>&1 || true
  rm -f "$HOME/Library/Preferences/$d.plist"
done
exit $status
