# AbsClash Android

AbsClash 的独立 Android 版。APK、应用数据、签名和 GitHub 更新渠道独立于 [AbsClash 桌面版](https://github.com/Johnson-Tang2019/AbsClash)。

Android 包名为 `io.github.johnson_tang2019.absclash.android`，发布目标为 `arm64-v8a`。仪表盘、配置、Tailscale 和工具位于底部导航。默认使用与应用图标一致的粉色主题（`#F276A3`），浅色和深色跟随系统。工具中保留代理页面，HTTP 捕获开启时可从底部导航打开请求页面。

## Tailscale

先准备一个有效的代理配置，再在 Tailscale 页面登录。应用会打开内嵌 Mihomo 出站提供的 HTTPS 授权页面。授权后，应用可显示本机与当前节点可见设备的地址，并主动检测对端的直连、DERP 或设备中继路径。设备范围由 Tailnet 策略决定。

Tailscale 出站用于访问可见设备。连接检测验证内嵌节点的链路，实际应用流量仍受代理规则、访问权限和 Android VPN 接管范围影响。IPv6 访问需要启用 IPv6 并允许该地址进入 VPN。应用保留现有订阅、脚本、hosts 和 Android VPN 排除设置。

## 应用代理流量

Android 仪表盘最下端按应用显示本次内核运行期间经 VPN 转发的代理上传和下载量。卡片显示流量最多的五个应用，点「查看全部」可展开完整列表。无法确定包名的流量归入「未识别应用」，例如多个包共享 UID、Android 未返回归属，或配置关闭应用识别。统计随内核进程结束而清空。

## 检查更新

在「工具 → 关于 → 检查更新」中手动检查。自动检查沿用应用设置。更新源为本仓库的 GitHub Releases，发布时附带 APK 和 SHA-256 摘要，下载后校验摘要并交由 Android 系统安装器确认。Android 要求升级包使用同一签名和有效版本号。

## 构建

使用 Flutter 3.50.1、Go 1.27.0、Rust 1.99.0（含 Android ARM64 目标）、JDK 21、Android SDK 37 和 NDK 28.2.13676358。构建时从源码生成启用 `with_gvisor` 的 Android 内核。 Windows 构建时将 `ANDROID_NDK_HOME` 指向上述 NDK，并将 `LIBCLANG_PATH` 指向本机可用的 `libclang.dll` 或其所在目录，用于 Rust 绑定生成。

```sh
flutter pub get --enforce-lockfile
dart tool/package.dart android --arch arm64 --env stable --tag v1.0.1
dart tool/package.dart merge dist --out release
```

正式签名在本机或发布环境中注入 `ABSCLASH_ANDROID_KEYSTORE`、`ABSCLASH_ANDROID_STORE_PASSWORD`、`ABSCLASH_ANDROID_KEY_ALIAS`、`ABSCLASH_ANDROID_KEY_PASSWORD`。保留同一个签名密钥。未提供签名时，构建使用独立的 `.dev` 调试包名。

## 源码与许可

- [FlClash](https://github.com/concord-net/FlClash/tree/deba70d80d2af509171f9c6465de9d14719f0399) 提供 Flutter 客户端基础。
- [FlClash Clash.Meta](https://github.com/chen08209/Clash.Meta/tree/fea29264f541cba170bb8b7dda84697aa1dbcc3b) 提供 Mihomo 内核，源码及 Tailscale 改动位于 `core/Clash.Meta`。
- [prism_ui](https://github.com/chen08209/prism_ui/tree/cae9a43572bddb9b20b9350ef7fde3f434a758c7) 提供界面组件，固定源码位于 `plugins/prism_ui`。

本项目保留各上游许可证及署名，见 [LICENSE](LICENSE) 和对应源目录。构建所需的两个上游子模块源码随仓库提供，可直接从此仓库构建。
