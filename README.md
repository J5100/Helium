# Helium 天气改版

基于 Helium 3.2.6，App 版本 1.0.0。天气数据改读中央气象台，天气地址支持离线搜索。

![Helium 1.0.0 设置页](image/4.png)

## 功能

- **天气地址**：设置页底部点「天气地址」，离线搜索省/市/区县并保存对应中央气象台站点代码；也可切回自动定位。
- **中央气象台数据**：系统自带天气源的温度、体感、最高/最低温、湿度、天气状况等改读中央气象台（中国气象局）数据。
- **底部悬浮按钮**：天气地址与“导出天气诊断日志”固定在页面底部，不再遮挡天气服务商。
- **署名入口**：底部新增 `pujie5200/修改者/天气定位`，样式与天气地址一致，点击打开本仓库。

![搜索天气地址](image/2.png)
![选择地址](image/3.png)
![底部悬浮按钮](image/1.png)

## 安装

1. 从 [Releases](https://github.com/pujie5200/Helium/releases/latest) 下载 v1.0.0 安装包。
2. 用 TrollStore 安装或覆盖安装。
3. 打开 Helium → 设置 → 底部「天气地址」，搜索并选择所在省/市/区县。
4. 覆盖安装后重新打开 Helium；若未生效，注销一次再打开。

## 说明

- 需 TrollStore 或越狱环境；其他系统版本未逐一测试。
- 本项目是基于 Helium 3.2.6 的**非官方修改版**，按原仓库 GPL-3.0 许可证分发；与原版作者及 Apple 官方无关，原作者未对本修改版背书。

## 源码

- 天气改版源码与构建说明：[`weatherfix/`](weatherfix/)（见 [`weatherfix/BUILD.md`](weatherfix/BUILD.md)）
- 发布包使用的资源与权限文件：[`release/v1.0.0/`](release/v1.0.0/)

## 致谢

原版 Helium：[LeminLimez](https://github.com/leminlimez)。原版致谢：[Lessica](https://github.com/Lessica/TrollSpeed)、[Fuuko](https://github.com/AsakuraFuuko)、[BomberFish](https://github.com/BomberFish)、[Cowabunga](https://github.com/leminlimez/Cowabunga)。天气改版：[pujie5200](https://github.com/pujie5200/Helium)。
