#!/bin/bash
# Build an isolated copy without replacing the installed app or restarting Finder.
set -euo pipefail
cd "$(dirname "$0")/.."
derived="$PWD/.build/MenuTrial"
app="$derived/Build/Products/Release/FinderTools.app"
xcodebuild -quiet -project FinderTools.xcodeproj -scheme FinderTools -configuration Release \
    -destination 'platform=macOS,arch=arm64' -derivedDataPath "$derived" \
    FINDERTOOLS_VARIANT=.trial 'FINDERTOOLS_LABEL= 试用版' \
    CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO ENABLE_HARDENED_RUNTIME=YES build
codesign --verify --deep --strict "$app"
if [[ -d "$app/Contents/PlugIns/FinderToolsTests.xctest" ]]; then
    echo '构建目录中存在测试组件，请在独立目录运行测试，再清理并重新构建试用版。' >&2
    exit 1
fi
check_id() {
    [[ "$(plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist")" == "$2" ]]
}
check_id "$app" com.wheat.FinderTools.trial
check_id "$app/Contents/PlugIns/FinderToolsExtension.appex" com.wheat.FinderTools.trial.FinderToolsExtension
check_id "$app/Contents/Helpers/FinderToolsMenuHelper.app" com.wheat.FinderTools.trial.MenuHelper
[[ "$(plutil -extract CFBundleURLTypes.0.CFBundleURLSchemes.0 raw "$app/Contents/Info.plist")" == findertools.trial ]]
printf '试用版构建完成\n%s\n' "$app"
