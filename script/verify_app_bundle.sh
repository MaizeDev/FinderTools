#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 || -z "$1" ]]; then
    echo "Usage: $0 /path/to/FinderTools.app" >&2
    exit 2
fi

fail() {
    printf 'Bundle verification failed: %s\n' "$*" >&2
    exit 1
}

[[ -d "$1" ]] || fail "App directory not found: $1"
app="$(cd -- "$1" && pwd -P)"
contents="$app/Contents"
extension="$contents/PlugIns/FinderToolsExtension.appex/Contents"

assert_plist_string() {
    local plist="$1" key="$2" expected="$3" actual
    actual="$(/usr/bin/plutil -extract "$key" raw -expect string "$plist")" || fail "Cannot read $key in $plist"
    [[ "$actual" == "$expected" ]] || fail "$key in $plist: expected $expected, found $actual"
}

[[ -x "$contents/MacOS/FinderTools" ]] || fail "FinderTools executable is missing"
[[ -x "$extension/MacOS/FinderToolsExtension" ]] || fail "Embedded Finder Sync executable is missing"
assert_plist_string "$contents/Info.plist" CFBundleDisplayName RightMenu
assert_plist_string "$extension/Info.plist" CFBundleDisplayName 'RightMenu Finder Extension'
assert_plist_string "$contents/Resources/zh-Hans.lproj/InfoPlist.strings" CFBundleDisplayName '右键菜单'
assert_plist_string "$extension/Resources/zh-Hans.lproj/InfoPlist.strings" CFBundleDisplayName '右键菜单访达扩展'
assert_plist_string "$contents/Info.plist" CFBundleIdentifier com.wheat.FinderTools
assert_plist_string "$extension/Info.plist" CFBundleIdentifier com.wheat.FinderTools.FinderToolsExtension
assert_plist_string "$extension/Info.plist" NSExtension.NSExtensionPointIdentifier com.apple.FinderSync
assert_plist_string "$extension/Info.plist" NSExtension.NSExtensionPrincipalClass FinderToolsExtension.FinderSync

verify_url_scheme() {
    local plist="$contents/Info.plist" type_count scheme_count i j scheme
    type_count="$(/usr/bin/plutil -extract CFBundleURLTypes raw -expect array "$plist")" || return 1
    for (( i=0; i<type_count; i++ )); do
        scheme_count="$(/usr/bin/plutil -extract "CFBundleURLTypes.$i.CFBundleURLSchemes" raw -expect array "$plist" 2>/dev/null)" || continue
        for (( j=0; j<scheme_count; j++ )); do
            scheme="$(/usr/bin/plutil -extract "CFBundleURLTypes.$i.CFBundleURLSchemes.$j" raw -expect string "$plist" 2>/dev/null)" || continue
            [[ "$scheme" != findertools ]] || return 0
        done
    done
    return 1
}

verify_url_scheme || fail 'Host does not declare the findertools URL scheme'

assert_template() {
    local path="$contents/Resources/blank.$1" entries entry
    /usr/bin/unzip -tqq "$path" || fail "Invalid template archive: $path"
    entries="$(/usr/bin/unzip -Z1 "$path")" || fail "Cannot list template archive: $path"
    for entry in '[Content_Types].xml' '_rels/.rels' "$2"; do
        /usr/bin/grep -Fx -- "$entry" <<< "$entries" >/dev/null || fail "$path does not contain $entry"
    done
}

assert_template docx word/document.xml
assert_template xlsx xl/workbook.xml
assert_template pptx ppt/presentation.xml
/usr/bin/codesign --verify --deep --strict "$app" || fail "Code signature validation failed: $app"

printf 'Verified app, embedded Finder Sync bundle, signatures, and Office template archives: %s\n' "$app"
