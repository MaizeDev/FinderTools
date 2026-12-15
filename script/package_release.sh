#!/usr/bin/env bash
#
# 构建 FinderTools（Release）并调用 dmgkit 生成带安装界面的 DMG。
#
# 用法：
#   ./script/package_release.sh [版本号] [--regenerate-background] [--no-build]
#
#   版本号默认取 FinderTools.xcodeproj 里的 MARKETING_VERSION（当前 1.2.0）。
#   --regenerate-background  交给 dmgkit 按 dmgkit/config.env 重绘背景，
#                            并更新 dmgkit/lib/assets/（定稿图随之改变）。
#   --no-build               跳过 xcodebuild，直接打包上一次的 Release 产物。
#
# 依赖：
#   - Xcode 命令行工具（xcodebuild / codesign / hdiutil）
#   - dmgkit：仓库同级的 ../dmgkit，或 $DMGKIT_DIR，或 PATH 里的 make-dmg
#     见 https://github.com/MaizeDev/dmgkit
#
# 版式、背景、图标位置在 dmgkit 里维护；本仓库不再保留 script/dmg/ 副本，
# 只把安装说明（doc/dmg/install-guide.txt）通过 dmgkit 的 --guide 传进去。
#
# 本脚本不联网、不需要开发者证书，也不修改系统设置。
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="FinderTools"

die() {
  echo "错误：$*" >&2
  exit 1
}

# ---------- 参数 ----------
VERSION=""
REGENERATE_BACKGROUND=0
SKIP_BUILD=0

for arg in "$@"; do
  case "$arg" in
    --regenerate-background) REGENERATE_BACKGROUND=1 ;;
    --no-build)              SKIP_BUILD=1 ;;
    -h|--help)
      sed -n '3,20p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      [[ -z "$VERSION" ]] || die "只能指定一个版本号（多余的参数：$arg）"
      VERSION="$arg"
      ;;
  esac
done

if [[ -z "$VERSION" ]]; then
  # 与 Xcode 构建时写入 Info.plist 的值保持同源，避免 DMG 名字和 App 版本不一致。
  VERSION="$(xcodebuild -project "$ROOT_DIR/FinderTools.xcodeproj" \
               -scheme "$APP_NAME" -configuration Release \
               -derivedDataPath "$ROOT_DIR/.build/PlanVersionProbe" \
               -showBuildSettings 2>/dev/null |
             awk -F' = ' '/^ *MARKETING_VERSION = /{print $2; exit}')"
  [[ -n "$VERSION" ]] || die "读取 MARKETING_VERSION 失败，请显式传入版本号"
fi

if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+([.][0-9]+)?$ ]]; then
  die "版本号格式不正确，例如：1.1 或 1.2.0（收到：$VERSION）"
fi

DERIVED_DATA="$ROOT_DIR/.build/ReleaseDerivedData"
BUILT_APP="$DERIVED_DATA/Build/Products/Release/$APP_NAME.app"
DIST_DIR="$ROOT_DIR/dist"
DMG_PATH="$DIST_DIR/$APP_NAME-$VERSION.dmg"
INSTALL_GUIDE="$ROOT_DIR/doc/dmg/install-guide.txt"

# ---------- 定位 dmgkit ----------
resolve_dmgkit() {
  local candidate
  for candidate in "${DMGKIT_DIR:-}" "$ROOT_DIR/../dmgkit" "$HOME/Desktop/Github 项目/dmgkit"; do
    [[ -n "$candidate" && -x "$candidate/make-dmg" ]] || continue
    (cd -P "$candidate" && pwd -P)
    return 0
  done
  if command -v make-dmg >/dev/null 2>&1; then
    dirname "$(cd -P "$(dirname "$(command -v make-dmg)")" && pwd -P)/$(basename "$(readlink "$(command -v make-dmg)" 2>/dev/null || command -v make-dmg)")"
    return 0
  fi
  return 1
}

DMGKIT="$(resolve_dmgkit)" || die "找不到 dmgkit。请把 https://github.com/MaizeDev/dmgkit \$HOME/Desktop/Github 项目/dmgkit，或用 DMGKIT_DIR 指定。"
MAKE_DMG="$DMGKIT/make-dmg"
[[ -f "$INSTALL_GUIDE" ]] || die "缺少安装说明：$INSTALL_GUIDE"

echo "==> dmgkit：$DMGKIT"

# ---------- 1/3 构建 ----------
if [[ "$SKIP_BUILD" -eq 1 ]]; then
  echo "==> 1/3 跳过构建（--no-build）"
  [[ -d "$BUILT_APP" ]] || die "没有可用的产物：$BUILT_APP"
else
  echo "==> 1/3 构建 Release（${APP_NAME} ${VERSION}）"
  xcodebuild \
    -project "$ROOT_DIR/FinderTools.xcodeproj" \
    -scheme "$APP_NAME" \
    -configuration Release \
    -destination "platform=macOS,arch=arm64" \
    -derivedDataPath "$DERIVED_DATA" \
    CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
    ENABLE_HARDENED_RUNTIME=YES \
    clean build
fi

[[ -d "$BUILT_APP" ]] || die "构建产物不存在：$BUILT_APP"

# ---------- 2/3 校验 ----------
echo "==> 2/3 校验签名与版本"
codesign --verify --deep --strict --verbose=2 "$BUILT_APP"

BUILT_VERSION="$(defaults read "$BUILT_APP/Contents/Info" CFBundleShortVersionString)"
[[ "$BUILT_VERSION" == "$VERSION" ]] \
  || die "产物版本 ${BUILT_VERSION} 与目标版本 ${VERSION} 不一致（改项目里的 MARKETING_VERSION）"

printf 'dmgkit：%s（%s）\n' \
  "$DMGKIT" "$(git -C "$DMGKIT" log --oneline -1 2>/dev/null || echo '非 git 工作副本')"

# ---------- 3/3 交给 dmgkit 出图 ----------
echo "==> 3/3 生成 DMG（dmgkit make-dmg）"
mkdir -p "$DIST_DIR"
rm -f -- "$DMG_PATH"

DMGKIT_ARGS=(
  "$BUILT_APP"
  -v "$VERSION"
  -o "$DIST_DIR"
  --guide "$INSTALL_GUIDE"
)
[[ "$REGENERATE_BACKGROUND" -eq 1 ]] && DMGKIT_ARGS+=(--regenerate)

# 安装说明里写着未签名/未公证的事实，这里再确认一次，避免误以为已公证。
if codesign -dv --verbose=2 "$BUILT_APP" 2>&1 | grep -q "Authority=Developer ID Application"; then
  echo "注意：产物带 Developer ID 签名，安装说明仍是“未公证”文案，请同步更新 $INSTALL_GUIDE"
fi

"$MAKE_DMG" "${DMGKIT_ARGS[@]}"

# ---------- 结果 ----------
[[ -f "$DMG_PATH" ]] || die "make-dmg 未在预期位置生成 DMG：$DMG_PATH"
hdiutil verify "$DMG_PATH"
SIZE_BYTES="$(stat -f%z "$DMG_PATH")"
SIZE_HUMAN="$(du -h "$DMG_PATH" | awk '{print $1}')"
SHA256="$(shasum -a 256 "$DMG_PATH" | awk '{print $1}')"
echo "DMG：$DMG_PATH"
echo "大小：$SIZE_BYTES 字节（${SIZE_HUMAN}）"
echo "SHA-256：$SHA256"
