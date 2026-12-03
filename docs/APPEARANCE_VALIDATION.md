# 外观适配验证

日期：2026-09-22。PRD v1.4，App 0.3.0 增量。只操作演示数据及测试模拟器，没有删除用户真实照片。

## 2026-09-24：统一极简界面

最新界面采用共享的 `KachaPalette` / `KachaButtonStyle`，明确指定主按钮文字与底色，保留深色按钮文字回归。列表行与背景统一，截图复核与 8 组按钮 OCR 通过。参见 [UI 优化与验证](UI_REFRESH.md)。

## 2026-09-23：修复深色模式的开始按钮文字

用户报告“选择范围”页右下角按钮在深色模式下没有文字。复现确认：`borderedProminent` 继承 `.primary` 色调，在深色模式下背景变白，但默认文字仍为白色；辅助功能名称和点击都正常，旧测试因而未发现可见性问题。

为“开始整理”及同样配色的“查看并处理”明确指定系统 label 色作为底色、systemBackground 色作为文字色，保持浅色黑底白字、深色白底黑字。

- 新增 UI 回归对按钮实际截图执行本地文字识别，不只检查辅助功能名称。覆盖深浅色 × 中英文 × 可用／无匹配照片禁用，共 8 种组合。
- 修复前复现深色中英文文字不可见：`build/ScopeButtonBeforeFix.xcresult`。第一次修复后检查曾在导航转场中截到裁切文字；测试改为等待完整文字渲染，避免把动画中间帧当成显示失败。
- 最终模拟器验证 `build/ScopeButtonVerified.xcresult`：1 个 UI 用例通过，8 种组合全部通过。
- iPhone 12 / iOS 26.6 真机 `build/DeviceScopeButton-20260923.xcresult`：同一用例通过，0 失败、0 跳过。真机日志：`build/device-scope-tests.log`。
- 本次是局部配色修改，没有改动整理、筛选或删除逻辑；没有重跑其他无关功能的完整回归。

截图：[深色开始按钮](screenshots/appearance-button-fix/dark-zh-Hans-enabled.png)、[浅色开始按钮](screenshots/appearance-button-fix/light-zh-Hans-enabled.png)。

## 自动化结果

- iOS：最终完整 XCTest **45 通过，0 失败，0 跳过**；40 项领域/状态/本地化测试，5 项 UI 测试。运行于 PhotoOrganize Prototype（iPhone 17 Pro，iOS 26.5）模拟器，使用当前 Xcode SDK 编译。
- 新 UI 测试覆盖设置内浅色/深色切换、像素采样核对弹层实际外观、保存偏好、重启后保持深色、回到跟随系统，以及整理进度不丢失。
- 既有 UI 流程覆盖英文最大辅助字号、离线/双语/重启待复核、受保护照片管理，以及离线读取中英文隐私政策。
- 浏览器共享行为 VM 测试：**81 项通过**（`scripts/test_web.cjs`），包括切换外观不改变任务、队列、保护及设置弹层。
- 独立外观测试：**8 项通过**（`scripts/test_appearance.cjs`），执行实际初始化脚本，覆盖无偏好默认系统、系统变化、显式覆盖、恢复系统、重载、无效值、写入失败、跨标签同步。浅深主题的主要/次要/危险文字在指定中性表面及填充动作上的 WCAG 对比度均至少 4.5:1。
- 上述 89 项网页测试是 JavaScript / 颜色校验，不是 89 条真实浏览器端到端测试。

证据：`build/appearance-test-results.json`、`build/web-tests-appearance.log`、`build/appearance-tests.log`。

最终原生结果包：
`~/Library/Developer/XcodeBuildMCP/workspaces/photo_organize-3670cb7c6744/result-bundles/test_sim_2026-09-22T12-34-00-300Z_pid15525_355c1b03.xcresult`

## 实际界面检查

- 原生首页：在模拟器系统浅色启动，保持 App 在前台切到系统深色，首页、文字、状态栏实时更新；测试后恢复模拟器浅色。
- 原生设置：Light 与 Dark 当场切换，弹层颜色与勾选一致；重启仍保持 Dark，选择 System 成功。最终测试加入表面像素采样，防止只验证选项而遗漏显示。
- 原生深色工作区、复核、保护页面均在 UI 回归中经过；导出截图确认字体、操作区域与背景可辨。演示截图保持浅色内容，与真实照片一样不随主题变色。
- 浏览器：390×844 英文及 320×640 中文；检查设置、首页、逐张、批量、详情、复核与取消确认框。窄屏无横向溢出，外观选择每项约 49.5 px；长设置可滚动，完成按钮固定在弹层顶部。
- 浏览器深色刷新与中英切换保持外观；切回 System 不改变当前第几张、已整理数量和待删选择。深色选中标记为浅底深字，照片 `filter: none`。测试页面无 console error/warn。
- 使用 localhost 独立测试来源；用户 127.0.0.1 页面原有 7 项待复核仍保留。临时测试标签关闭，viewport 已恢复。

## 修复过程

第一轮 44/45 通过：外观选项新增后，旧隐私政策 UI 测试未滚动到虚拟化列表底部；修复测试滚动策略后通过。截图复核另外发现设置弹层未即时同步根页面外观，补充弹层外观绑定与实际像素断言，最终重新执行完整 45 项并通过。

编译保留一个已有 `VNRequest.usesCPUOnly` 弃用提示，未影响本轮功能与测试。

## 截图

- [深色设置](screenshots/kacha-settings-dark-en.png)
- [浅色设置](screenshots/kacha-settings-light-en.png)
- [深色工作区](screenshots/kacha-workspace-dark-en.png)
- [重启后深色设置](screenshots/kacha-settings-dark-restored-en.png)

## 边界

未完成 iOS 17 / 18 各版本、不同 OLED 实机、VoiceOver、增强对比度＋减少透明度所有组合的专项验收。网页系统媒体事件由自动测试驱动，真实浏览器测试覆盖手动覆盖/恢复与页面效果；没有修改用户 Mac 的系统主题。真机 iCloud、Live Photo 与飞行模式资源边界沿用之前待验收列表。来源/设备组合筛选本轮只有调研方案，未实现或声称真实样本识别通过。
