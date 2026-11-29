#!/bin/sh
set -eu

DIR=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$DIR/../.." && pwd)
BUILD="$DIR/.build"

mkdir -p "$BUILD"

swiftc -O -o "$BUILD/make-delta" \
    "$DIR/main.swift" \
    "$ROOT/APP/Services/Download/FileDeltaPatch.swift"

exec "$BUILD/make-delta" "$@"
