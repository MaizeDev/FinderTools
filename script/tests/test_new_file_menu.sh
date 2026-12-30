#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ARTIFACT_ROOT="$ROOT_DIR/.build/new-file-menu-tests"
mkdir -p "$ARTIFACT_ROOT"
run_dir="$(mktemp -d "$ARTIFACT_ROOT/run.XXXXXXXX")"

# Exercise menu construction and URL encoding without calling NSWorkspace.open.
xcrun swiftc -module-cache-path "$ARTIFACT_ROOT/ModuleCache" \
    "$ROOT_DIR/script/tests/finder-menu/main.swift" \
    "$ROOT_DIR/script/tests/finder-menu/NewFileMenuTests.swift" \
    "$ROOT_DIR/script/tests/finder-menu/OpenWithMenuTests.swift" \
    "$ROOT_DIR/FinderToolsExtension/MenuBuilder.swift" \
    "$ROOT_DIR/FinderToolsExtension/CommandSender.swift" \
    "$ROOT_DIR/FinderToolsExtension/MainAppLiveness.swift" \
    "$ROOT_DIR/Shared/ApplicationMenuOption.swift" \
    "$ROOT_DIR/Shared/ApplicationMenuTags.swift" \
    "$ROOT_DIR/Shared/MenuConfiguration.swift" \
    "$ROOT_DIR/Shared/NewFileType.swift" \
    "$ROOT_DIR/Shared/SelectionMatcher.swift" \
    -o "$run_dir/test-new-file-menu"
"$run_dir/test-new-file-menu" 2>&1 | tee "$run_dir/test.log"
printf 'New-file and Open With menu test log: %s\n' "$run_dir/test.log"
