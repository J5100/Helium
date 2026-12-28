# 天气改版修改说明（GPL-3.0）

本修改版基于 [AsakuraFuuko/Helium](https://github.com/AsakuraFuuko/Helium) 的 `weatherapi` 快照 `2348402fe9fd2e8a330cfd7a9d67798c4426776e`，上游 Helium 为 [LeminLimez/Helium](https://github.com/LeminLimez/Helium)。原项目及上游 Helium 的版权归原作者所有，整体继续按 GNU GPL v3.0 分发；许可证全文见 [`LICENSE`](LICENSE)。

修改者：J5100（<https://github.com/J5100/Helium>），角色“修改者 / 天气定位”。修改日期：2026-12-27（天气改版）、2026-12-28（v1.0.0 发布版；署名与仓库地址更新）。

本修改版相对原快照的改动：

- 补充天气占位符别名、系统源降水概率字段、QWeather 降水量取值和格式说明。
- 系统源当前温度、体感、最高/最低、湿度和地区改读中央气象台（中国气象局）数据，按当前城市动态选站，失败时回退旧源。
- 设置页新增离线天气地址搜索，本地行政区划匹配后保存对应中央气象台站点代码；支持切回自动定位。
- 设置页底部固定“天气地址”和“导出天气诊断日志”悬浮按钮；在“天气地址”上方显示可点击的署名 `J5100/修改者/天气定位`。
- App 内版本显示为 3.3；仓库源码及 Release 资源中的 `Info.plist` 同步为 3.3（GitHub Release 标签仍为 v1.0.0）。
- 保留原版作者和致谢；README 补充 J5100 的“天气改版”署名。
- 修改版包含独立的 `HeliumWeatherFix.dylib` 注入模块；v1.0.0 源码见 [`weatherfix/HeliumWeatherFix.m`](weatherfix/HeliumWeatherFix.m)、[`weatherfix/HeliumCredit.m`](weatherfix/HeliumCredit.m)、[`weatherfix/HeliumTimerFix.m`](weatherfix/HeliumTimerFix.m)，构建说明见 [`weatherfix/BUILD.md`](weatherfix/BUILD.md)，发布资源见 [`release/v1.0.0/`](release/v1.0.0/)。
- 原程序的版权、许可证和原作者署名均保留；本修改版为非官方修改版，不表示原作者对本修改版背书。

## 第三方数据

- 离线行政区划名称来自 [modood/Administrative-divisions-of-China](https://github.com/modood/Administrative-divisions-of-China)，许可证为 WTFPL v2；许可证文本保存在 [`release/v1.0.0/third_party/Administrative-divisions-of-China-LICENSE.txt`](release/v1.0.0/third_party/Administrative-divisions-of-China-LICENSE.txt)。
- 天气站点名称/代码和天气数据来自中央气象台（中国气象局）公开网站/接口，实际可用性以官方接口为准。
