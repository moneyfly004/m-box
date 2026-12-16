#!/usr/bin/env bash
# 本地 macOS 构建 + 稳定签名
#
# 为什么需要它：Xcode 的 CodeSign 是构建的最后一步，任何"构建阶段脚本"里做的
# 签名都会被它覆盖回 ad-hoc（本仓库 2026-10-31 实测：加了脚本阶段仍产出 adhoc）。
# 所以必须在 flutter build 结束**之后**再签一次。
#
# 目的：让 App 的 designated requirement 锚定证书（而非 cdhash），
# 这样重新构建后钥匙串授权依然有效，不会反复弹「想使用钥匙串机密信息」。
# CI 上没有该证书，本脚本不参与 CI，构建流程不受影响。
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/macos/Build/Products/Release/MBox.app"
IDENT="${APPLE_SIGN_IDENTITY:-LocalDev}"
ENT="macos/Runner/Release.entitlements"

flutter build macos --release

if [ ! -d "$APP" ]; then
  echo "找不到产物: $APP" >&2
  exit 1
fi

# 内置 sing-box 内核：CI 是在 flutter build 之后手动 cp 的；本地构建也必须做，
# 否则 App 能启动但连接时报「未找到 sing-box 内核二进制」。按下面顺序找内核。
SINGBOX_VERSION="${SINGBOX_VERSION:-1.14.4}"
case "$(uname -m)" in
  arm64)  SB_ARCH="darwin-arm64" ;;
  x86_64) SB_ARCH="darwin-amd64" ;;
  *) echo "不支持的架构: $(uname -m)" >&2; exit 1 ;;
esac
KERNEL="${SINGBOX_KERNEL:-}"
if [ -z "$KERNEL" ]; then
  for cand in \
    "build/singbox-$SB_ARCH/sing-box" \
    ".core_dl/sing-box-$SINGBOX_VERSION-$SB_ARCH/sing-box" \
    "build/singbox/sing-box"; do
    if [ -f "$cand" ]; then KERNEL="$cand"; break; fi
  done
fi
if [ -z "$KERNEL" ] || [ ! -f "$KERNEL" ]; then
  echo "未找到 sing-box 内核；先运行 bash tool/fetch_singbox.sh $SINGBOX_VERSION（或 SINGBOX_VERSION=$SINGBOX_VERSION bash tool/fetch_kernel_ci.sh $SB_ARCH）" >&2
  exit 1
fi
cp "$KERNEL" "$APP/Contents/MacOS/sing-box"
chmod +x "$APP/Contents/MacOS/sing-box"
echo "已内置内核: $KERNEL"

if ! security find-identity -p codesigning 2>/dev/null | grep -q "$IDENT"; then
  echo "未找到签名身份 $IDENT → 保持 Xcode 的 ad-hoc 签名" >&2
  exit 0
fi

if [ -s "$ENT" ]; then
  codesign --force --deep --sign "$IDENT" --timestamp=none --entitlements "$ENT" "$APP"
else
  codesign --force --deep --sign "$IDENT" --timestamp=none "$APP"
fi
codesign --verify --deep --strict "$APP"
echo "✅ 已用 $IDENT 签名: $APP"

if [ "${1:-}" = "--install" ]; then
  echo "安装到 /Applications …"
  rm -rf "/Applications/MBox.app"
  ditto "$APP" "/Applications/MBox.app"
  codesign --verify --deep --strict "/Applications/MBox.app"
  echo "✅ 已安装: /Applications/MBox.app"
fi
