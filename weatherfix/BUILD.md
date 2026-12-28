# Helium 天气改版 v1.0.1 构建说明

## 基础

- 主程序：Helium 3.2.6（[LeminLimez/Helium](https://github.com/LeminLimez/Helium) 的上游代码，[AsakuraFuuko/Helium](https://github.com/AsakuraFuuko/Helium) 的 `weatherapi` 快照 `2348402fe9fd2e8a330cfd7a9d67798c4426776e`，GPL-3.0）。
- 1.0.1 发布包以 Helium 3.2.6 的可运行包为底，替换 `Payload/Helium.app/HeliumWeatherFix.dylib`，将 App 内显示版本设为 3.4，并用 `patch_default_format.py` 把预编译主程序的默认天气格式替换为 `{l}{i}{n}{ts}({lts}~{hts})[湿度{h}%][{pg}]`（GitHub Release 标签为 v1.0.1）。
- 主程序未重新编译；v1.0.1 的运行时改动来自下面的三个 Objective-C 源文件，另外用源码同步 + 二进制替换方式更新了默认天气格式。

## 源码

- `weatherfix/HeliumWeatherFix.m`：天气数据源、占位符、离线天气地址匹配
- `weatherfix/HeliumCredit.m`：底部悬浮按钮、天气地址搜索 UI、署名链接
- `weatherfix/HeliumTimerFix.m`：HUD timer 的运行时修补
- `weatherfix/patch_default_format.py`：替换预编译 Helium 主程序中默认天气格式字符串及三处引用（State 默认值、输入框占位、初始化默认参数）
- `weatherfix/add_dylibs_cl.py`：为 dylib 添加系统库 load command
- `release/v1.0.1/entitlements.plist`：发布包签名使用的基础包 entitlements
- `release/v1.0.1/resources/`：发布包使用的 `Info.plist`（3.4）、中英文本地化文件（含推荐天气设置说明）

仓库中的 `weatherfix/HeliumWeatherFix.dylib` 是早期 CI 产物，不是 v1.0.1 Release 附件；要复现 1.0.1 请用上面的源码重新编译。

## 工具

- LLVM clang 与 ld64.lld（target `arm64-apple-ios14.0`，iPhoneOS 16.1 SDK）
- zsign 1.1.3（ad-hoc 签名）
- Python 3

## 编译 dylib

以下命令中的路径以仓库根目录为准，`<SDK>` 换成 iPhoneOS 16.1 SDK 路径：

```sh
clang -target arm64-apple-ios14.0 -isysroot <SDK> -fobjc-arc -O2 -c weatherfix/HeliumWeatherFix.m -o HeliumWeatherFix.o
clang -target arm64-apple-ios14.0 -isysroot <SDK> -fobjc-arc -O2 -c weatherfix/HeliumCredit.m -o HeliumCredit.o
clang -target arm64-apple-ios14.0 -isysroot <SDK> -fobjc-arc -O2 -c weatherfix/HeliumTimerFix.m -o HeliumTimerFix.o

ld64.lld -arch arm64 -platform_version ios 14.0 16.1 -dylib \
  -install_name @executable_path/HeliumWeatherFix.dylib -undefined dynamic_lookup \
  -o HeliumWeatherFix.raw.dylib HeliumWeatherFix.o HeliumCredit.o HeliumTimerFix.o

python3 weatherfix/add_dylibs_cl.py HeliumWeatherFix.raw.dylib HeliumWeatherFix.dylib
zsign -a HeliumWeatherFix.dylib
```

## 组装与签名

1. 将 `HeliumWeatherFix.dylib` 放入基础包的 `Payload/Helium.app/`。
2. 用 `release/v1.0.1/resources/Info.plist`（App 内显示版本 3.4）覆盖同名文件，并覆盖其中的中英文 `Localizable.strings`。
3. 对预编译主程序应用默认格式替换（只适用于与基础包一致的 Helium 二进制）：

```sh
python weatherfix/patch_default_format.py Payload/Helium.app/Helium
```

4. 用 `release/v1.0.1/entitlements.plist` 重签整个 App：

```sh
zsign -a -f -e release/v1.0.1/entitlements.plist Payload/Helium.app
```

5. 将 `Payload` 压缩为 `.tipa`。

基础包主程序需包含 `LC_LOAD_DYLIB @executable_path/HeliumWeatherFix.dylib`。v1.0.28 基础包已包含；从原始 Helium 源码重编时需先注入该加载命令。

## 许可证

本修改版及新增源码按 GPL-3.0 提供；见 [`LICENSE`](../LICENSE) 和 [`NOTICE-天气改版.md`](../NOTICE-天气改版.md)。
