# 2026-11-10 小轮次真机回归

设备：有线连接的 iPhone 12，iOS 27.0.1。使用当前生产源码生成隔离工程 `build/DeviceValidation20261110/PhotoOrganize.xcodeproj`，标识 `com.photoorganize.prototype.devicevalidation`。

## 最终结果

以成功定向复测覆盖同名用例，累计 **119 项不同用例通过、1 项显式联网地名服务测试未启用、0 项仍失败**。不是首次运行零失败。

| 项目 | 结果 |
|---|---|
| 原生单元与服务 | 117 项中116通过、1跳过；包含17项小轮次/历史领域与状态集成用例 |
| 新功能界面回归 | 中英文浅深色下随机轮次、全部保留完成、月份历史、重看、重启，以及最大辅助字号继续任务、找回稍后，2项通过 |
| 真实 PhotoKit | 复用已有专用相册的两张文字测试图片，验证相机字段、有/无型号及相册成员；通过 |
| 真实图库只读 UI | 限定测试相册恰好两张、型号筛选恰好一张，重启后结果一致；通过，约213秒 |
| Release 签名构建 | 0.42（6）通过，最终安装到独立测试标识并不带测试参数正常启动 |
| 测试版原状态 | 还原测试前进度和偏好，启动前回读494字节进度文件及99字节偏好文件，均逐字节一致 |
| 原版 App | `com.photoorganize.prototype` 仍为0.3.0（3）；未覆盖、卸载或重置 |

PhotoKit 用例已经包含在116项单元/服务通过数内，不重复相加。三项界面用例包含真实图库只读回归。地名服务测试默认不联网，本轮没有额外启用。

## 本轮发现和修正

1. 首次 UI 初始化等待系统启用自动化超时。机主直接在手机输入密码后重新执行，没有在聊天中提供密码。
2. 英文网格中的批量保留点击曾落到照片上。保留按钮改为由内部标签撑满实际点击宽度；缩略图显式限制点击区域，避免裁剪外内容拦截相邻控件。修改后两条小轮次真机 UI 回归通过，并在最终套件再次通过。
3. iPhone 12 在最大字号下需要多次滚动，原辅助函数仅滚动一次；较远的 SwiftUI List 行也可能尚未实例化。自动化改为先滚动查找，再严格检查可点击性，并在目标可见时停止查询；未放宽照片数或筛选数断言。
4. 真实图库只读 UI 首次因范围页新增内容后来源入口在屏幕下方而失败。修正自动化滚动后定向复测通过；保留失败记录。

生产功能修改仅涉及按钮和缩略图的点击区域；额外修改为 UI 自动化滚动与诊断信息。没有执行真实系统照片删除；两张既有测试图片继续保留。用于月份历史和稍后行为的界面测试使用 Debug 演示夹具，不能当作个人全库行为的完整验收。

## 本地证据

均位于 `build/DeviceValidation20261110/`：

- `SmallRoundsDevice.xcresult`、`small-rounds-device.log`：首轮单元通过、UI系统自动化等待超时。
- `SmallRoundsUIAuthorized.xcresult`、`small-rounds-ui-authorized.log`：授权后发现点击和滚动问题的原始记录。
- `SmallRoundsHitArea.xcresult`、`small-rounds-hit-area.log`：点击区域调整后的两项真机UI通过。
- `FinalDeviceSuite.xcresult`、`final-device-suite.log`：116项单元/服务与两条新功能UI通过，另一个只读UI因滚动问题失败。
- `RealLibraryUIFinal.xcresult`、`real-library-ui-final.log`：真实图库只读用例最终通过。
- `results-summary.json`、`release-build-final.log`、`release-verification.json`：去重结果、签名构建和Release不含Debug夹具参数的检查。
- `restoration-verification.json`、`original-app-preserved.json`、`final-release-install.json`、`final-normal-launch.json`、`normal-entry-verification.json`：状态恢复、原版保留、最终安装启动与系统相册入口确认。
- `tested-production-fingerprint.json`：本轮最终生产源码摘要。

仅含演示内容的真机截图：[范围预设](screenshots/device-small-rounds/Small-round-zh-Hans-scope.png)、[全部保留完成](screenshots/device-small-rounds/Small-round-en-all-kept.png)、[月份进度](screenshots/device-small-rounds/Small-round-zh-Hans-months.png)。真实图库测试产生的原始诊断仅保存在本机，不作为公开素材。

## 仍未覆盖

实际飞行模式、完整iCloud故障重试、真实系统删除成功/取消及最近删除、万级个人图库的持续扫描和滚动、完整VoiceOver专项仍不计为通过。只读用例耗时包含自动化查找、滚动和重启等待，不能当作用户手动操作耗时或全库性能指标。

测试结束后已恢复独立测试版的原进度与偏好，再安装签名Release 0.42（6）并正常打开系统相册入口。没有上传TestFlight或提交新App Store构建。
