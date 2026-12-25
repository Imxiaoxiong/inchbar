#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p build
clang -O2 -c Sources/Probe.c -o build/Probe.o
common=(
  -whole-module-optimization -module-cache-path "${INCHBAR_CACHE:-build/cache}"
  -import-objc-header Sources/Probe.h Sources/Core.swift Sources/Projects.swift Sources/Store.swift Sources/Monitor.swift Sources/Trends.swift
  Sources/Glyph.swift Sources/Personal.swift Sources/QuickTools.swift Sources/Dimming.swift Sources/NativeDisplay.swift Sources/Brightness.swift
  Sources/Resources.swift Sources/Quota.swift Sources/ServiceStatus.swift build/Probe.o -framework IOKit -lsqlite3 -lz
)
python3 Scripts/generate_catalog.py --empty build/empty-services.swift
swiftc "${common[@]}" build/empty-services.swift Tests/MissingCLI.swift -o build/check-empty
build/check-empty
python3 Scripts/generate_catalog.py --fixture build/check-services.swift
swiftc "${common[@]}" build/check-services.swift Tests/ServiceTests.swift Tests/Checks.swift -o build/check
build/check "$@"
