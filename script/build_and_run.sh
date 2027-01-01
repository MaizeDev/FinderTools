#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-run}"
APP_NAME="FinderTools"
BUNDLE_ID="com.wheat.FinderTools"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DERIVED_DATA="$ROOT_DIR/.build/DerivedData"
BUILT_APP="$DERIVED_DATA/Build/Products/Debug/$APP_NAME.app"
APP_BINARY="$BUILT_APP/Contents/MacOS/$APP_NAME"
EXTENSION_BINARY="$BUILT_APP/Contents/PlugIns/FinderToolsExtension.appex/Contents/MacOS/FinderToolsExtension"

usage() {
  echo "usage: $0 [run|--build|--test|--debug|--logs|--telemetry|--verify]" >&2
  exit 2
}

if [[ "$#" -gt 1 ]]; then
  usage
fi

case "$MODE" in
  run|--build|build|--debug|debug|--logs|logs|--telemetry|telemetry|--verify|verify)
    ACTION=build
    ;;
  --test|test)
    ACTION=test
    ;;
  *)
    usage
    ;;
esac

# Keep developer builds in the checkout. Do not stop other copies, replace an
# installed app, change extension registration, or restart Finder implicitly.
xcodebuild \
  -project "$ROOT_DIR/FinderTools.xcodeproj" \
  -scheme "$APP_NAME" \
  -configuration Debug \
  -destination "platform=macOS,arch=$(uname -m)" \
  -derivedDataPath "$DERIVED_DATA" \
  "$ACTION"

if [[ ! -x "$APP_BINARY" || ! -x "$EXTENSION_BINARY" ]]; then
  echo "The Debug build is missing the app or its embedded Finder extension: $BUILT_APP" >&2
  exit 1
fi

open_app() {
  /usr/bin/open "$BUILT_APP"
}

case "$MODE" in
  --test|test)
    "$ROOT_DIR/script/tests/test_folder_authorization.sh"
    "$ROOT_DIR/script/tests/test_menu_preferences.sh"
    "$ROOT_DIR/script/tests/test_extension_configuration.sh"
    "$ROOT_DIR/script/tests/test_new_file_menu.sh"
    printf 'Debug app and embedded Finder extension: %s\n' "$BUILT_APP"
    ;;
  --build|build)
    printf 'Debug app and embedded Finder extension: %s\n' "$BUILT_APP"
    ;;
  run)
    open_app
    ;;
  --debug|debug)
    lldb -- "$APP_BINARY"
    ;;
  --logs|logs)
    open_app
    /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\" OR process == \"FinderToolsExtension\""
    ;;
  --telemetry|telemetry)
    open_app
    /usr/bin/log stream --info --debug --style compact --predicate "subsystem == \"$BUNDLE_ID\""
    ;;
  --verify|verify)
    open_app
    for (( attempt = 0; attempt < 10; attempt++ )); do
      if ps -ax -o comm= | grep -Fx -- "$APP_BINARY" >/dev/null; then
        printf 'Debug app is running: %s\n' "$BUILT_APP"
        exit 0
      fi
      sleep 1
    done
    echo "The Debug app did not start at the expected path. Quit any other copy and try again: $BUILT_APP" >&2
    exit 1
    ;;
esac
