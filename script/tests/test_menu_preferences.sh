#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ARTIFACT_ROOT="$ROOT_DIR/.build/menu-preferences-tests"
mkdir -p "$ARTIFACT_ROOT"
run_dir="$(mktemp -d "$ARTIFACT_ROOT/run.XXXXXXXX")"

# Exercise host settings and extension cache together, without app launch or IPC.
xcrun swiftc -default-isolation MainActor -module-cache-path "$ARTIFACT_ROOT/ModuleCache" \
    "$ROOT_DIR/script/tests/menu-preferences/main.swift" \
    "$ROOT_DIR/FinderTools/Models/FinderMenuPreferences.swift" \
    "$ROOT_DIR/FinderToolsExtension/ExtensionConfigurationStore.swift" \
    "$ROOT_DIR/Shared/ApplicationMenuOption.swift" \
    "$ROOT_DIR/Shared/MenuConfiguration.swift" \
    "$ROOT_DIR/Shared/NewFileType.swift" \
    -o "$run_dir/test-menu-preferences"
"$run_dir/test-menu-preferences" 2>&1 | tee "$run_dir/test.log"
printf 'Menu preferences test log: %s\n' "$run_dir/test.log"
