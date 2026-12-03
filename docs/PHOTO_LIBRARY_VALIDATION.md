# 原生图库与恢复流程验收

验收日期：2026-09-20。设备为本任务新建的 `PhotoOrganize Prototype`，iPhone 17 Pro / iOS 26.5，UDID `5624E2AB-A97C-4591-AA6F-F51F404675EC`。这是模拟器运行验收，不代表真机及 iCloud 场景已验证。

## 演示流程回归

`scripts/simulator_smoke.py` 已完整运行通过 8 项，结果保存在 `build/simulator-smoke.json`，日志在 `build/simulator-smoke.log`：

1. 逐张标为待删和撤销。
2. 保留、待删选择在滑动与批量模式之间共享。
3. 模拟处理失败后保留原选择。
4. 进程重启后恢复任务、模式和待删项。
5. 启动恢复提示可选“稍后”，返回首页后同一进程不重复弹出。
6. 再次启动后，恢复提示可直接进入待删清单。
7. 取消演示处理确认，待删选择不清空。
8. 确认演示处理后，仅移除选中的演示项并报告结果。

启动提示实际显示了待处理照片缩略图。见 [恢复提示截图](screenshots/ios-recovery.png) 及对应 `.ax.json`。

自动化修复依据：安装的 idb 默认瞬时触摸会间歇性未被 iOS 26 开关接受；改用 150 ms 接触后，截图与 AXValue 均确认开关由 0 变为 1。脚本仍等待真实 AXValue 和后续失败提示，未放宽断言。演示确认显示为无单独取消按钮的系统 popover，脚本在已经截图确认的弹层外区域点击取消。

## PhotoKit 系统图库验收

仅向本任务专用模拟器导入当时的 `sample01.jpg` 两份及 `sample02.jpg` 一份。首次授权窗口和 App 均显示该模拟器系统图库共有 9 项，包括已有模拟器样片和新导入的 3 项。未连接用户个人设备或 iCloud 账户。2026-09-25 已从当前 App 源码移除这两张样片及其余两张 Unsplash 演示照片；本段是历史验证记录，不能用于复现当前版本。

| 项目 | 实测结果 | 证据 |
|---|---|---|
| 系统相册授权与读取 | 通过系统权限弹窗允许访问后，App 读取并显示 9 项 | [权限](screenshots/ios-system-permission.png)、[读取结果](screenshots/ios-system-home.png) |
| 原始内容重复检测 | 扫描后显示重复照片 1 组；组内为导入的两张相同猫照片，共 2 项 | [CPU 兼容复测结果](screenshots/ios-system-analysis-cpu.png)、[重复组](screenshots/ios-system-duplicates.png) |
| 批量选择与复核 | 从该重复组选择 1 项，进入真实系统图库待删清单 | [待删复核](screenshots/ios-system-review.png) |
| 系统删除确认取消 | 点击 App 的删除按钮触发 PhotoKit 系统确认，选择 `Don’t Allow`；App 显示“删除已取消，待删选择已保留” | [系统确认](screenshots/ios-system-delete-confirmation.png)、[取消反馈](screenshots/ios-system-cancel-alert.png) |
| 取消后的数据与进度 | 待删仍为 1 项，页面显示“处理未完成，选择已保存”；返回首页系统图库仍为 9 项 | [取消后复核](screenshots/ios-system-cancelled.png)、[取消后数量](screenshots/ios-system-after-cancel.png) |

**没有确认任何真实系统图库删除。** 本次只验收系统确认与取消路径。完成 CPU 兼容性复测后，已使用 App 的 `--reset-demo` 参数恢复为演示图库、12 项、无当前任务和恢复弹层。专用系统测试图库未发生删除，仍保持 9 项。见 [最终演示首页](screenshots/ios-final-home.png)。

每张截图旁均保存同名 `.ax.json`，用于对应实际屏幕文字、可访问性标识和状态。结构化结果在 `build/photo-library-validation.json`，也附入 `build/simulator-smoke.json` 的 `systemLibrary` 字段。

## 分析器兼容性复测

首轮扫描显示重复 1 组、相似 0 组，同时提示 9 项未完整验证。`build/vision-simulator.log` 在对应扫描中记录 9 次 `Failed to create espresso context`。随后仅在 `targetEnvironment(simulator)` 下启用 Vision CPU 执行，保持特征模型、相似阈值及真机代码路径不变。

重新构建、安装并扫描同一 9 项系统图库后：重复仍为 1 组，相似为 0 组，“尚未完整验证”提示消失，即当前检查未完成数为 0。结果已截图并保存 AX 证据：[CPU 兼容复测](screenshots/ios-system-analysis-cpu.png)。本次验证的是该数据集上分析流程能够完成；没有相似照片正样本，不能以 0 相似组推导准确率。后端兼容修复未改 UI，已通过的 8 项交互没有重复运行。

## 本次尚未验证

- 相似照片正样本、相似阈值准确率和真机运行效果仍需验证。
- Live Photo 动态与声音、iCloud 仅缩略图、离线资源、受限权限变化、实际系统删除成功与同步结果，均需要单独的真机样本验收。
- 没有进行万张图库性能、内存压力、耗电和长期进度恢复测试。

## 当前工具环境

Xcode 的 `xcrun simctl` 目前指向首次初始化引导脚本，会尝试升级 CoreSimulator。测试使用系统已安装的真实二进制：

```sh
/Library/Developer/PrivateFrameworks/CoreSimulator.framework/Versions/A/Resources/bin/simctl
~/.local/bin/idb
```

真实 simctl 可以正常对该专用设备安装、启动、截图，idb 可以读取 AX 结构和执行触摸。未重启或终止公共系统服务，未关闭、擦除或修改其他模拟器。
