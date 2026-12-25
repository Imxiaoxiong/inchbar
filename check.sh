#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p build
clang -O2 -c Probe.c -o build/Probe.o
common=(
  -whole-module-optimization -module-cache-path "${INCHBAR_CACHE:-build/cache}"
  -import-objc-header Probe.h Core.swift Projects.swift Store.swift Monitor.swift Trends.swift
  Glyph.swift Personal.swift QuickTools.swift Dimming.swift NativeDisplay.swift Brightness.swift
  Resources.swift Quota.swift ServiceStatus.swift build/Probe.o -framework IOKit -lsqlite3 -lz
)
python3 generate_catalog.py --empty build/empty-services.swift
swiftc "${common[@]}" build/empty-services.swift Tests/MissingCLI.swift -o build/check-empty
build/check-empty
python3 generate_catalog.py --fixture build/check-services.swift
swiftc "${common[@]}" build/check-services.swift ServiceTests.swift Checks.swift -o build/check
build/check "$@"
