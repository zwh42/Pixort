# 0.45（9）发布前真机验收

## 最新状态：已提交，等待 Apple 审核

2026-11-15 17:59（北京时间）提交成功。版本状态及审核状态均为 WAITING_FOR_REVIEW，已关联对应构建。AFTER_APPROVAL 保持不变，审核通过后自动发布；中国大陆依然 available=true／AVAILABLE。尚未达到新版可下载状态。

本次恢复时浏览器中的 ICP 警告及所有权确认窗已消失；代理没有点击所有权确认。Apple 接受了后续提交。CLI 将旧的空草稿视为不可复用而跳过，生成上述正式提交；未取消旧草稿。证据：`review-submit-resumed-result.json`、`review-status-submitted.json`、`version-submitted.json`、`territories-after-submit.json`、`review-waiting-045.jpg`。

以下保留全过程的原始记录；涉及“未提交”“等待备案确认”的描述为早先阶段，不代表当前状态。

状态：进行中；0.45（9）已上传，Apple 处理中，尚未提交审核。用户要求完成完整真机测试后发布；剩余真机检查未完成前仅准备商店草稿。

最终进展：Apple 已处理构建为 VALID，并已关联到 0.45；最终严格校验 0 错误／0 警告／0 阻断。实际审核提交曾被 Apple ICP 校验接口拒绝：`Your developer name does not match MIIT's records.` 尚未正式提交。已保留空的 READY_FOR_REVIEW 草稿（submittedDate=null、0 items），修复后应复用，不能重复创建。

中国大陆（CHN）实际销售状态为 available=true／AVAILABLE；未经机主明确授权不移除地区，也不猜填备案实名。已向机主提出修正真实备案或明确授权变更大陆销售范围的选择。证据：`review-submit.log`、`review-submission-after-error.json`、`review-items-after-error.json`、`territories-at-icp-blocker.json`、`final-readiness.json`。

最新范围（2026-11-15）：机主明确跳过辅助功能人工检查，并要求“确保相似照片、重复照片工作，不用每次打开从零开始，然后发布”。因此有限权限、真实断网／蜂窝、辅助功能与剩余实况样本验收均保留未完成／跳过记录，不再阻止按最新指令提交。核心路径已由本轮通过的真机与单元测试证明：真实重复图识别成功；缓存 Vision 特征继续匹配新增相似图；重建分析器或恢复后台任务后已有原图／特征／内容读取为 0；新增 1 张只读取新增项；App 重启恢复分析结果的 UI 用例通过。

商店草稿 0.45 中英 6 张新截图均 COMPLETE，审核说明已更新，发布策略 AFTER_APPROVAL。上传构建正在 Apple 处理；等待有效构建后关联、最终校验、提交审核。支持页与声明的中英隐私页直接访问均为 HTTP 200；CLI URL 安全检查警告另保留在原始校验记录中。

## 本轮目标与隔离

- 当前源码：原生设计优化、内容分类、增量原图／特征缓存和后台恢复；最低 iOS 18。
- 实测设备：有线连接 iPhone 12，iOS 27.0.1；Xcode 27.2。
- 新测试 App：`com.photoorganize.prototype.releasecheck`（图甄发布测试／Pixort Release Test）。既有原版、日常测试版和上一轮测试版不覆盖、不卸载、不重置。
- 正式包名 `com.photoorganize.prototype`。实时查询 0.44（8）已上线、没有进行中的审核；本地拟发布 0.45（9）。
- 复用六张既有公开／合成样本验证分类与缓存；真实删除只使用本轮新建的带标记照片。个人图库仅用于明确的只读性能／iCloud 验证。

所有原始结果保存在 `build/DeviceRelease20261114-Design/`。含权限弹窗或个人图库的原始截图仅留在本机测试证据中，不复制到公开演示或商店截图。

## 已取得的证据

| 检查 | 结果 | 证据 |
|---|---|---|
| 最终全部单元／领域／服务 | 180 项中 164 通过、16 条件跳过、无失败 | `FullUnitFinalConnected.xcresult`；早先 `FullUnitNormal` 为 177 项 |
| 实际高温策略 | serious 时自动内容识别推迟，手动内容识别完成；恢复 nominal 后策略通过 | `PowerThermalPolicy.xcresult`、`PermissionAndEnvironment.xcresult` 的策略用例 |
| 六张真实 PhotoKit 分类、缓存、范围 | 通过；2 张人物、4 张未检出人物，猫／食物／风景／文字符合样本，热读取 0 | `LocalPhotoKit.xcresult`、`LocalPhotoKitMetrics/content-summary.json` |
| 真实原图与特征增量 | 热读取 0／0，新增一张读取 1／1，新旧重复图正确匹配 | `LocalPhotoKitMetrics/incremental-summary.json` |
| 后台冷处理与恢复 | 6 张成功，恢复后原图／特征／内容读取 0／0／0 | `LocalPhotoKitMetrics/background-summary.json` |
| 签名准备 | 复用的商店描述文件 ACTIVE，证书及描述文件到 2027-11-10 有效 | `profile-live.json`、`signing-profile-check.json` |
| 本地发布文案 | 中英 JSON 格式、字段与长度检查通过 | `metadata-local-validation.json` |
| 真实 Wi-Fi 与原件 | 下载 3,454,121 字节，允许并发整理、优先本地原件；通过 | `StableWiFiNative.xcresult`、`StableWiFiMetrics/stage.json` |
| 真实图库显示、来源与地点 | 大图库显示性能、2 张来源元数据样本、深圳／上海／北京公开地点解析共 4 项通过 | `StableWiFiNative.xcresult` |
| 商店截图 | 中英各 3 张，1320×2868，均为自绘演示素材，逐张检查及尺寸校验通过 | `StoreScreenshots.xcresult`、`store-screenshot-receipt.json` |
| 正式 IPA | 0.45（9），iOS 18；严格签名验证通过、无开发测试入口、get-task-allow=false | `ipa-verification.json`、`codesign-verification.log` |
| 正式源码一致性 | 归档时记录的 50 个生产文件与当前源码一致 | `production-parity-resumed.json` |
| 完整真机 UI | 25/25 通过，无失败、无跳过 | `FullUI.xcresult`、`FullUI-summary.json` |
| 系统删除范围复核 | 仅本轮新建的 1 张测试照片移除，6 张识别样本保留，未请求永久删除 | `NativeCompletion.xcresult` 中 test06、`deletion-summary.json` |
| 大图库性能复核 | 17,207 项，首批 0.631 秒，完整索引 6.575 秒；600 项批量滚动 P95 16.72ms，热图缓存 3.96ms | `NativeCompletionMetrics/display_performance_completed.json` |

`NativeCompletion.xcresult` 共 3 项：显示性能与删除复核通过；Live Photo 播放因所查样本中未找到可用的本地实况资源失败，不能计为通过。`FullUnitFinal` 因 Mac 将设备识别为离线而未启动；用户重新连接后继续验收。

2026-11-15 下午重新连接后，`FullUnitFinalConnected` 完成 180 项（164 通过、16 条件跳过、无失败）。隔离 Release 应用与仅 UI 的方案已编译成功；`ReleaseReadOnly` 和 `ReleaseReadOnlyRetry` 都在系统启用 automation mode 时超时，未执行用例，不计为 App 测试通过。已直接安装并启动 Release 应用，等待机主按只读步骤完成进入与滚动回归。此为自动化工具限制的手工回归替代，不将初始化失败伪装成成功。

首轮 `FullUnit.xcresult` 在实际 critical 高温下有两项自动分类用例因工作被主动推迟而失败（3 个断言）。没有关闭温度保护或将其标为通过；降温后以完整 `FullUnitNormal` 重跑全部用例通过。另新增当前电量／温度策略的行为检查。

机主确认权限初轮检查中手动点了“允许完全访问”，干扰了拒绝路径。后续独立的 `PermissionNoInterference.xcresult` 已完整通过拒绝、重启保持拒绝和恢复完全访问。初轮 `PermissionAndEnvironment.xcresult` 不计为通过，以独立成功复测为准。

## 发布前仍需完成

- 实际移动数据：**用户明确要求跳过（没有可用蜂窝数据）**。不执行、不计通过；已有状态机／受控网络用例继续验证，不能替代真实移动网络。
- 飞行模式／真实离线／网络切换：**用户于 2026-11-15 明确要求停止并跳过**；已停止等待断网的用例，不执行、不计通过。
- Wi‑Fi：真实原件下载与并发整理已完成。
- 所有 25 项 UI 用例已完成，中英、浅深色、最大辅助字号、筛选、历史、保护、撤销、复核与权限均通过。
- 真实系统删除的取消／确认；PhotoKit 复核；机主查看“最近删除”并恢复测试照片。
- 真实有限照片权限、Live Photo、VoiceOver、Reduce Motion；只读大图库性能。
- 有限照片权限：用户于 2026-11-15 明确跳过，不计通过。Release 的进入、滚动、返回由机主确认正常；最近删除的本轮测试图已由机主恢复。实况复测的样本诊断显示当前测试 App 可读取 0 张图片，正在核对访问权限与设备上的样本；尚未通过，不据此声称实况播放成功。
- 签名 Release 真机回归、正式归档／IPA 安全与配置检查、商店资料校验、上传处理与提交读回。

自动化替身、模拟器和强制后台启动结果与真实网络／真实系统动作分开记录，不将其互相替代。iOS 自然后台调度的具体时间、所有硬件型号及所有物理温度环境不属于可穷尽保证。
