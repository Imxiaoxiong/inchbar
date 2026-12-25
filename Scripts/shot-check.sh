#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p build
clang -O2 -c Sources/Probe.c -o build/shot-test.o
swiftc -Onone -whole-module-optimization -module-cache-path "${INCHBAR_CACHE:-build/cache}" -import-objc-header Sources/Probe.h Sources/Shots.swift Tests/ShotTests.swift build/shot-test.o -framework IOKit -lsqlite3 -lz -o build/shot-check
build/shot-check "$@"
