#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ARTIFACT_ROOT="$ROOT_DIR/.build/extension-configuration-tests"
mkdir -p "$ARTIFACT_ROOT"
run_dir="$(mktemp -d "$ARTIFACT_ROOT/run.XXXXXXXX")"

# Compile the real store without the Finder plug-in, app launch or preferences domain.
xcrun swiftc -module-cache-path "$ARTIFACT_ROOT/ModuleCache" \
    "$ROOT_DIR/script/tests/extension-configuration/main.swift" \
    "$ROOT_DIR/FinderToolsExtension/ExtensionConfigurationStore.swift" \
    "$ROOT_DIR/Shared/ApplicationMenuOption.swift" \
    "$ROOT_DIR/Shared/MenuConfiguration.swift" \
    "$ROOT_DIR/Shared/NewFileType.swift" \
    -o "$run_dir/test-extension-configuration"
"$run_dir/test-extension-configuration" 2>&1 | tee "$run_dir/test.log"
printf 'Extension configuration test log: %s\n' "$run_dir/test.log"
