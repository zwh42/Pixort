# App 运行期间自动分析重复与相似照片

2026-11-13：已增加逐张缓存、断点恢复与系统 BGProcessing，当前行为和本轮验证见[增量分析](INCREMENTAL_ANALYSIS.md)。以下为 2026-11-10 初版记录。

日期：2026-11-10。替代此前必须进入分类或点击按钮的默认行为。同日已增加可持久化的自动分析开关及设置页手动开始／暂停入口。

## 当前行为

- 自动分析默认开启；设置页和范围页均有「自动分析重复与相似照片」开关，两处同步且跨重启保存。关闭时取消排队并停止正在进行的自动扫描，用户手动发起的扫描可继续；关闭后可以用分析按钮手动启动，点击分类本身不启动扫描。
- 自动分析开启时，用户授权且相册读取完成后，自动安排低优先级本地分析。无需进入范围页或点击分析按钮；首页显示进度和完成状态，普通整理仍可操作。首页、设置页及范围页统一显示线性进度条、百分比和已处理／总数，自动与手动分析共用实际扫描计数。
- 完成结果按照片范围签名校验，包含 0 组的结果跨重启复用。已有有效结果不会重复扫描，无法完整验证的云端或不支持资源也不会触发无限重试。
- 新增、删除、编辑照片及保护范围变化后，自动更新分析。连续变更合并等待 500 ms；同一时刻最多安排一个扫描。删除确认期间暂停调度，处理结束后再检查是否需要分析。
- 用户主动暂停后，本次 App 运行期间不自动重启；可通过现有按钮重新扫描。下次启动在开关开启时会重试未完成的扫描，从头开始，不冒充断点续扫。
- 扫描在后台执行器的 utility 优先级任务中运行。缺少的 iCloud 原件或预览在 Wi-Fi／有线下按需自动获取，使用移动数据前询问本次分析是否允许，详见[联网分析与验证](ANALYSIS_NETWORK_DOWNLOADS.md)。取消旧任务后使用代次校验，旧结果不能覆盖新结果；迟到进度不能覆盖完成状态。

这里的后台分析是 App 进程内的异步工作。未增加系统 BGProcessing 调度或承诺切出 App／进程终止后持续扫描；进程挂起期间受 iOS 管理。

## 验证

- SwiftPM：74 项通过、0 失败，见 `build/automatic-analysis-swift-tests.log`。
- iOS 全套单元测试：93 项通过、2 项需显式开启的集成测试跳过、0 失败，见 `build/AutomaticAnalysis-Tests.xcresult` 和 `build/automatic-analysis-tests.log`。
- 自动调度新增 5 项用例，覆盖去重调度、0 组缓存复用、缺资源不循环重试、照片新增更新、暂停与手动重启、下次启动重试、权限及空图库／忙碌状态、扫描期间保护照片与取消旧结果。
- 补充迟到进度保护与下次启动断言后，5 项自动调度用例和 1 项双语 UI 用例再次全部通过，见 `build/AutomaticAnalysis-Final.xcresult` 和 `build/automatic-analysis-final.log`。
- UI 在专用模拟器 `5624E2AB-A97C-4591-AA6F-F51F404675EC` 的既有 9 项样片上，中英文均停留首页等待自动分析完成，然后检查分类组数；关闭进程重启后验证缓存恢复，未点击任何分类或分析按钮启动首轮扫描。
- Release 模拟器构建通过，见 `build/automatic-analysis-release.log`。

截图：[中文首页自动完成](screenshots/auto-analysis-zh-hans-home.png)、[英文首页自动完成](screenshots/auto-analysis-en-home.png)。

本次没有改变相似识别阈值，没有验证相似照片准确率或万张图库扫描性能。没有覆盖安装到用户手机或提交商店。

## 手动开关补充验证

2026-11-10 增加 `AppSnapshot.automaticAnalysisEnabled` 可选字段，旧记录缺失时默认开启。修改开关先持久化，写入失败恢复原值；手动启动不改变自动分析偏好。

- 设置页、范围页共用同一开关。关闭后取消自动排队、停止自动扫描；手动扫描继续运行。再次开启时按需重新调度，包含快速关闭再开启、旧任务仍在退出中的情况。
- 设置页新增手动开始／重新分析和暂停按钮；范围页保留同样的手动控制。关闭自动分析后，点击分类仅选择类别，须点击分析按钮启动。
- SwiftPM 74 项通过；iOS 全套单元测试 98 项通过、2 项显式 opt-in 集成测试跳过、0 失败。日志 `build/analysis-switch-swift-tests.log`、`build/analysis-switch-tests.log`。
- 5 项新增单元测试覆盖偏好保存与重启、取消排队、关闭时停止自动扫描、手动扫描独立运行、快速切换及保存失败回滚。
- 原中英文首页自动扫描与重启复用 UI 用例通过。新 UI 用例分别在中英文验证设置页关闭、重启保留关闭状态、范围页同步、点击分类不扫描、手动扫描完成且开关仍关闭、再次打开开关；最终通过，见 `build/AnalysisSwitch-UI-Final.xcresult`、`build/analysis-switch-ui-final.log`。
- 首轮新 UI 用例点击了包含文字的 Toggle 行中心，未触发右侧原生开关，后续断言随之失败。改为点击右侧开关并将范围页滚回控件可见处后通过；首轮失败保留在 `build/AnalysisSwitch-Tests.xcresult`，未降低开关值或完成状态断言。
- Release 模拟器构建通过，日志 `build/analysis-switch-release.log`。

截图：[中文设置关闭自动分析](screenshots/analysis-switch-zh-hans-settings-off.png)、[英文设置关闭自动分析](screenshots/analysis-switch-en-settings-off.png)。本轮仍未覆盖安装到用户手机。

## 分析进度条

首页、设置页和范围页统一使用 `PhotoAnalysisProgressView`：显示原生线性进度条、百分比及「正在分析 已处理数/总数」。进度来自 `AppStore` 的真实扫描计数，不使用计时模拟；总数为本次扫描中未受保护的照片范围。自动与手动扫描共用进度，完成后由完成状态替换。零总数及越界计数会安全限制在 0–100%，并为 VoiceOver 提供百分比和处理数量。

- 10 项分析控制回归通过，见 `build/AnalysisProgress-Tests.xcresult` 和 `build/analysis-progress-tests.log`。
- 同一结果包中的中英文自动扫描及重启复用 UI 回归通过。
- Release 模拟器构建通过，见 `build/analysis-progress-release.log`。
