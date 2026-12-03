# 新版 UI 真机验证 · 2026-09-24—25

设备：iPhone 12，iOS 26.6（23G71）。测试对象为 [极简体验调整](MINIMAL_APP_RESEARCH.md) 后的当前代码。

## 当前状态

**已完成：83 项通过、3 项可选集成测试跳过。新版 Release 0.3.0（2）已覆盖安装并正常启动，用户原进度与偏好已恢复并回读校验一致。**

- 72 项单元测试通过，2 项 opt-in 集成测试未启用而跳过。
- 11 项 UI 测试通过，1 项真实图库 opt-in 用例跳过；来源筛选与标签用例在 9 月 25 日恢复有线连接后单独复测通过，耗时 72.374 秒。
- 深浅色完整流程、最大辅助字号、固定按钮与撤销、完成页、保护与重启恢复、离线省市、地名搜索、双语隐私页及离线选择恢复均通过。
- “开始整理”按钮实际截图 OCR 通过：中英文 × 深浅色 × 可用／禁用，共 8 种状态。
- 未启用真实照片夹具创建、个人图库元数据扫描或联网地名服务 smoke test。本轮不创建、修改或删除系统照片。

## 中断与证据

1. 首次运行中，iOS 要求在手机输入密码开启 XCTest UI Automation。72 项单元测试已通过，UI runner 等待系统验证超时。用户完成验证后单独重跑 UI。
2. UI 重跑最后一项时，来源筛选面板未能打开，自动化只返回空应用层级。录像于操作后中断；最后可见画面中筛选入口已滚动到完整可见位置。
3. 初始连接为 `wired`，随后设备列表显示 `localNetwork`；设备详情查询和应用进程查询分别在 10 秒、15 秒超时，最终设备列表显示断开。9 月 25 日恢复数据线连接后，没有修改产品或测试代码，来源筛选、标签保存和重启恢复的同一用例复跑通过。本次汇总包含定向复测，不表示首次运行零失败。

测试前已停止应用，并备份最新 `state-v2.json` 和应用偏好；两份备份已解析验证并计算 SHA-256。原始备份保存在本机临时目录，位置记录在 `build/device-experience-backup.json`。9 月 25 日复测前再次备份了手机当前状态，记录在 `build/device-experience-resume-backup.json`；确认原有待复核、保护、来源索引和地名缓存均与原备份一致，手机仍为演示测试状态。

复测后重新构建并验证 Release 签名，覆盖安装后恢复原始两份文件。真机回读结果与测试前备份逐字节一致：整理状态 812279 字节，偏好 98 字节。随后不带测试参数正常启动成功，查询确认新版应用进程仍在运行；最终连接为有线，系统仍为 iOS 26.6。没有卸载应用或改动系统照片。

## 本地结果

- `build/DeviceExperience-20260924.xcresult` / `build/device-experience-first-summary.json`：单元测试及首次 UI runner 权限超时。
- `build/DeviceExperience-UI-20260924.xcresult` / `build/device-experience-ui-summary.json`：UI 重跑，10 通过、1 失败、1 跳过。
- `build/DeviceExperience-Source-20260925.xcresult` / `build/device-experience-source-summary.json`：最后一项来源流程复跑通过。
- `build/device-experience-tests.log`、`build/device-experience-ui-tests.log`：完整运行日志。
- `build/device-experience-source-retest.log`：来源流程定向复测日志。
- `build/device-experience-release-build.json`、`build/device-experience-release-install.json`：最终 Release 构建与安装。
- `build/device-experience-restore-verification.json`：原进度与偏好逐字节恢复校验。
- `build/device-experience-final-launch.json`、`build/device-experience-final-processes.json`、`build/device-experience-installed-app.json`：正常启动、运行进程和安装版本核验。
- Release 安装包位于 `build/AscDeviceDerivedData/Build/Products/Release-iphoneos/PhotoOrganize.app`，版本 0.3.0（2）。

真机截图和录像只用于本机诊断，没有加入项目交付截图。
