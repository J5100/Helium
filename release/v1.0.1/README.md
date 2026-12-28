# v1.0.1 发布包资源

本目录保存 1.0.1 发布包使用的资源和构建输入：

- `resources/Info.plist`：发布包的 `Info.plist`（App 内显示版本 3.4）
- `resources/zh-Hans.lproj/Localizable.strings`
- `resources/en.lproj/Localizable.strings`
- `entitlements.plist`：签名用 73 项 entitlements（取自 v1.0.28 基础包）
- `third_party/Administrative-divisions-of-China-LICENSE.txt`：离线地址数据源的 WTFPL 许可证

v1.0.1 变更：默认天气格式替换为 `{l}{i}{n}{ts}({lts}~{hts})[湿度{h}%][{pg}]`；应用内“天气格式说明”在三种天气源下均新增“推荐天气设置”，与默认格式一致。

Release 附件：`Helium-weather-v1.0.1.tipa`（5,515,979 字节，SHA256 `5CD3C78A62C65F451B78EF1363EF811583C656132F01F2CB51E804D621E5C971`）。

构建说明见 [`weatherfix/BUILD.md`](../../weatherfix/BUILD.md)，修改内容和版权说明见 [`NOTICE-天气改版.md`](../../NOTICE-天气改版.md) 与 [`LICENSE`](../../LICENSE)。
