# macOS 本地构建与排障

测试环境：macOS 26.6、Xcode 26.3、Flutter 3.44.4（2026-12）。

## 快速路径

```bash
cd <仓库根目录>
bash tool/fetch_singbox.sh 1.14.4      # 若本机尚无内核（也可放好 .core_dl 缓存）
bash tool/build_macos_local.sh --install
```

`build_macos_local.sh` 会：release 构建 → 把 sing-box 内核放进 `MBox.app/Contents/MacOS/` →
用 `LocalDev` 签名 → 校验 → `--install` 时替换 `/Applications/MBox.app`。
替换前请自行备份旧版（2026-12-17 升级的旧版备份在 `~/Downloads/MBox-1.0.4-backup-20261217.app`）。

内核查找顺序：`build/singbox-<darwin-arm64|amd64>/sing-box` → `.core_dl/sing-box-<版本>-<平台>/sing-box`
→ `build/singbox/sing-box`；也可用环境变量 `SINGBOX_KERNEL` 显式指定。

首次启动若弹出“MBox 想要访问你钥匙串中的密钥 flutter_secure_storage_service”，
输入登录密码并选择“始终允许”。更换签名/构建后可能再弹一次。

## 手动步骤（等价）

```bash
flutter pub get
flutter build macos --release
APP=build/macos/Build/Products/Release/MBox.app
cp .core_dl/sing-box-1.14.4-darwin-arm64/sing-box "$APP/Contents/MacOS/sing-box"
chmod +x "$APP/Contents/MacOS/sing-box"
codesign --force --deep --sign LocalDev --timestamp=none \
  --entitlements macos/Runner/Release.entitlements "$APP"
codesign --verify --deep --strict "$APP"
# 退出旧的 MBox 后：
ditto "$APP" /Applications/MBox.app
```

## Xcode 26.3 构建挂起（DVTDownloadsQueryAssets / MetalToolchain）

现象：`flutter build macos` 或 `xcodebuild -showBuildSettings` 长时间卡住。
`sample` 可见调用栈停在 `DVTDownloadsQueryAssets()`，查询 `com.apple.MobileAsset.MetalToolchain`；
同时 `xcodebuild -showComponent MetalToolchain` 也一直不返回，`mobileassetd` 对查询无响应。
本机还发现 Wi-Fi 上残留了指向不可用端口的系统代理（`127.0.0.1:9981`），会拖慢/打断 Xcode 的
网络请求；已用 `networksetup -setwebproxystate Wi-Fi off`（以及 secure/socks）关闭。

本机实测可用的绕过（让 xcodebuild 不再查询可下载 Metal 工具链）：

```bash
defaults write com.apple.dt.xcodebuild IDEMetalToolchainDownloadableEnabled -bool NO
defaults write com.apple.dt.xcodebuild IDEMetalToolchainAlwaysNeedsDownloadable -bool NO
defaults write com.apple.dt.xcodebuild IDEMetalToolchainAllowInstalledFallback -bool YES
defaults write com.apple.dt.xcodebuild DVTDownloadablesMobileAssetsEnabled -bool NO
```

设置后 `xcodebuild -showBuildSettings` 约 1 秒完成，release/debug 构建正常。
这只影响 xcodebuild 的“可下载 Metal 工具链”查询，不影响 App 运行。若要恢复默认：

```bash
for k in IDEMetalToolchainDownloadableEnabled IDEMetalToolchainAlwaysNeedsDownloadable \
         IDEMetalToolchainAllowInstalledFallback DVTDownloadablesMobileAssetsEnabled; do
  defaults delete com.apple.dt.xcodebuild "$k" 2>/dev/null || true
done
```

注意：Xcode 26 起 Metal 工具链是独立组件；彻底修复可安装 MetalToolchain
（`xcodebuild -downloadComponent MetalToolchain`）或重启 mobileassetd/系统后再启用查询。

## 神灯短 TTL 订阅

连接/切换神灯线路时，MBox 会向订阅站的 `/shendeng-refresh?token=...&node=...` 申请该线路的新
凭据，并在连接前写入内核配置（`lib/core/services/shendeng_refresh_service.dart`、
`ProxyNode.withEndpoint`）。已连接状态下切换神灯线路会断开重连以重建配置（仅热切 selector
不会更换内核里的旧 password）。相关回归：`test/shendeng_refresh_test.dart`、
`test/shendeng_switch_test.dart`。
