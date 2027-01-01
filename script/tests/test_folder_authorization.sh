#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ARTIFACT_ROOT="$ROOT_DIR/.build/folder-authorization-tests"
mkdir -p "$ARTIFACT_ROOT"
run_dir="$(mktemp -d "$ARTIFACT_ROOT/run.XXXXXXXX")"

# Match the app's default isolation; never launch the host or write preferences.
xcrun swiftc -default-isolation MainActor -module-cache-path "$ARTIFACT_ROOT/ModuleCache" \
    "$ROOT_DIR/script/tests/folder-authorization/main.swift" \
    "$ROOT_DIR/FinderTools/Services/FolderAuthorizationStore.swift" \
    "$ROOT_DIR/FinderTools/Models/AuthorizedFolder.swift" \
    "$ROOT_DIR/FinderTools/Services/PathContainment.swift" \
    -o "$run_dir/test-folder-authorization"
"$run_dir/test-folder-authorization" 2>&1 | tee "$run_dir/test.log"
printf 'Folder authorization test log: %s\n' "$run_dir/test.log"
