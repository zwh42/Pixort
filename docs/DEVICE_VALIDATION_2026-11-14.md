# 2026-11-14 真机回归：自动化阶段完成

按机主「先完成无需手动配合的测试」的选择，本轮已完成无需切换手机网络的回归。实际移动数据、飞行模式及部分人工专项仍未验收，不宣称所有真机场景均已覆盖。

设备为有线连接的 **iPhone 12／iOS 27.0.1**，编译使用 Xcode 27.2。项目最低 iOS 18；这台真机不能代替 iOS 18 真机兼容性验证。

## 最终结果

按同名用例的成功定向复测去重，**174 项原生／服务测试、25 项 UI 用例，共 199 个不同用例最终通过；2 项条件用例未执行，没有仍失败的用例**。另以签名 Release 包重复执行一项真实图库 UI 回归通过，不重复计入 199 项。

这不是首次运行零失败，也不是一次运行同时执行 199 项。完整单元回归为 173 项中 163 通过、10 跳过；随后显式开启真实 PhotoKit、性能、地名服务等检查，并补充三项原生和一项 UI 用例。最终统计、逐项来源及受测源码 SHA256 在本机 `build/DeviceValidation20261114/results-summary.json`。

| 范围 | 结果 | 验证边界 |
|---|---|---|
| 原有单元、领域、服务与原生视图 | 163 项通过 | 在真机运行，部分使用测试替身；不等同于全库端到端检查 |
| 生产 Vision 检测器 | 人物、猫、咖啡、草地、山景、合成文字断言通过 | 公开／合成素材，不读取系统人物姓名 |
| 真实 PhotoKit 分类与缓存 | 六张图片全部分类；2 张人物、4 张未检出人物；分类范围及重新加载通过 | 本轮自建专用相册，图片读取不允许联网 |
| 原图与图像特征增量 | 热缓存原图／特征读取均为 0；新增一张各读取 1 次，并匹配到旧重复图 | 真实 PhotoKit 资源；重复组包含新旧两张图片 |
| 真实图库后台冷分析及恢复 | 六张图片处理成功；重新加载后原图／特征／内容图片读取为 0／0／0 | AppStore 已进入后台状态，使用真实 PhotoKit 和独立缓存 |
| 系统 BGProcessing 入口 | 真机提交与调试器触发成功；成功完成回调一次；到期失败完成回调一次 | 调试器强制触发，不等同于自然调度时间验证 |
| 常规 UI | 21 项通过 | 中英文、浅深色、大字号、分类、滑动／批量、复核、撤销、历史、稍后、保护及来源；使用演示数据或六张自建图库 |
| 真实图库只读 UI | 2 项通过 | 全库进入与网格滚动；两张专用来源图片的相册、相机筛选及重启恢复；关闭自动分析 |
| 系统照片删除 | 取消、确认及重启状态 UI 通过；PhotoKit 复核通过 | 只删除本轮新建的标记测试图；六张识别样本仍全部可访问 |
| 照片权限 | 拒绝后设置入口、禁用整理及不重复弹窗通过；完全访问已恢复 | 仅重置独立测试 App 的权限 |
| iCloud／Wi-Fi | 本地前置探测及真实 Wi-Fi 原件获取通过 | 获取一张 2,407,910 字节原件；下载期间整理顺序与保留决定不变，未使用移动数据 |
| 在线地名服务 | 深圳、上海、北京中英文及区级结果通过 | 仅发送三个公共坐标，不发送个人照片或个人坐标 |
| Release | 签名构建、安装、真实全库只读 UI 回归及正常启动通过 | 独立测试标识，开发签名；未上传商店或 TestFlight |

实际移动数据询问弹窗和本次授权状态机已在真机以受控网络替身验证，不能算作真实移动网络下载通过。演示离线流程通过，也不能算作实际飞行模式验收。

## 大图库性能

真实图库在本项检查时有 **17,202 项**，测得：

- 基础照片列表回调：**0.819 秒**；相册成员与离线地点索引完整完成：**6.022 秒**。前者是服务层列表可用时间，不是整段 App 启动时间。
- 三张至少 1400 像素的照片本地高清预览符合尺寸要求；热缓存最慢 **3.69 毫秒**，复用同一准备好的图片。
- 600 张批量网格与本地分析并发时，采集 215 个显示帧间隔：P95 **16.72 毫秒**，最大 **16.85 毫秒**，超过 33.5 毫秒的帧为 **0**。
- 真实图库 UI 中，启动到可进入批量整理的自动化观测值为 Debug **3.76 秒**、Release **4.77 秒**，包含 XCTest 启动与查询开销。

性能数值来自本机本轮采样，不是对所有图库、网络和设备的保证。UI 六次滚动一轮的计时包含手势与自动化等待，不作为单次手动操作延迟。

## 隔离、测试素材与结束状态

隔离工程为 `build/DeviceValidation20261114/PhotoOrganize.xcodeproj`，测试 App 为 `com.photoorganize.prototype.devicetests`，显示名「图甄测试／Pixort Tests」。结束时安装的是 **Release 0.44（8）**，无测试启动参数，使用系统相册、没有活动整理任务，自动分析保持关闭。完全照片访问已经恢复。

结束时核对保留：

- 日常测试版 `com.photoorganize.prototype.devicevalidation` 仍为 **0.43（8）**。
- 原版 `com.photoorganize.prototype` 仍为 **0.3.0（3）**。

这两个既有 App 未覆盖、卸载或重置。本轮新建六张公开／合成识别样本和两张文字来源样本，继续保留在明确标记的测试相册中，合计八张。另新建两张独立删除样本，均已通过系统确认删除，未请求永久删除，未删除个人照片。

**21:13 后续修正：**机主反馈重复／相似分类没有结果。核实是上述只读测试结束时留下的关闭分析状态，个人全库尚未建立分组，而非已经分析完成且为零组。现已仅将独立测试版的自动分析恢复为开启，保留机主的当前任务、四项决定与待复核记录；重新加载只更新照片元数据。真机已开始核对 17,203 项本地原图，观测计数从 279 增长到 4,041。全库分析尚未完成，不将样本验证或测试通过数当作个人全库的分析结果。状态修正及语义一致性核对记录在 `user-analysis-restoration-verification.json`；本节之前的关闭状态是回归结束时的历史记录。

识别相册为「Pixort Content Tests 2026-11-14 (safe to delete)」；来源相册为「Kacha Test Photos (safe to delete)」。两轮删除各只允许一张独立新建样本进入整理任务，未使用识别样本或已有个人照片进行删除。

## 本轮修正与失败记录

最初两次 UI 运行器在启用系统自动化时等待 60 秒超时，没有执行 UI 用例。机主启用 UI 自动化并授予完全照片访问后，重试成功。

补测中发现全局 `--reset-demo` 会干扰单元测试及 UI 重启恢复；单元配置还必须移除 `PIXORT_DEMO_FIXTURES=1`，以验证正常启动忽略旧演示偏好。移除这些默认参数、让各用例自行设置后，完整单元回归与中英文重启恢复通过。真实系统图库 UI 始终明确限制在自建素材，完整图库只读用例则显式关闭分析。

新增系统删除用例首轮漏关取消后的「Notice」提示，且预期文案误写为 `1 items`；实际产品正确显示 `1 item`。修正自动化后，用第二张独立新建样本完整复测通过；两轮 PhotoKit 删除结果均已复核。未通过改变产品结果或放宽删除范围来掩盖失败。

产品代码的额外改动仅为 Debug 下显式限定 PhotoKit 测试范围；无效限定参数返回空列表，不退回个人全库。Release 二进制已检查不包含演示、性能测试范围参数或后台私有模拟调用。后续改动限于测试及文档，生产 Swift 源码与通过完整单元回归时的摘要一致。

## 尚未验收

- 实际移动数据原件下载、切换飞行模式及真实网络中断／恢复组合；机主本轮选择暂不配合网络切换。
- 最近删除中的实地查看和恢复（系统身份验证）、真实 Live Photo／视频播放组合及完整 VoiceOver 专项。
- 真实低电量、高温限制和长时间自然后台调度；强制启动与到期回调不能证明 iOS 何时会自然分配后台机会。
- iOS 18 真机及其他设备型号。

两个条件用例分别是 `DeviceICloudValidationTests.testRealCellularConsentAndDownload` 和有明确模拟器限定的 `BackgroundAnalysisStoreTests.testBackgroundEntrySuppressesCellularPromptAndExpirationCancelsAnalysis`。后者没有为追求通过数而移除平台保护；本轮已另外完成真实 PhotoKit 后台处理与真机系统调度回调检查。

## 本地证据

以下路径均相对于 `build/DeviceValidation20261114/`：

- `FinalCleanUnitRegression.xcresult`、`final-clean-unit-regression.log`：163 通过、10 条件跳过。
- `AuthorizedAutoAnalysisUI.xcresult`、`AuthorizedRemainingUI.xcresult`：1＋20 项常规 UI 通过。
- `OwnedPhotoKitAuthorized.xcresult`、`ExtendedPhotoKit.xcresult`：真实分类、增量缓存、后台冷分析与恢复。
- `RealLocalPerformance.xcresult`、`RealWiFiOriginal.xcresult`、`PublicGeocoder.xcresult`：全库本地性能、来源样本、真实原件获取与公共地名服务。
- `RealReadOnlyUI.xcresult`、`OwnedSystemDeletionUIFinal.xcresult`、`OwnedDeletionVerifiedFinal.xcresult`、`PermissionDenialAndRestoreUI.xcresult`：真实系统 UI、删除复核及权限恢复。
- `ReleaseRealReadOnlyUI.xcresult`、`signed-release-device-build.log`、`release-install.json`、`release-binary-verification.json`：签名 Release 与其只读 UI 回归。
- `local-performance-metrics.json`、`wifi-original-metrics.json`、`deletion-metrics-final.json`、`ExtendedPhotoKitMetrics/background-summary.json`：匿名指标。
- `background-success-lldb.log`：成功路径原始 LLDB 转录；处理六张、成功回调一次、已取消后续测试请求并分离调试器。
- `background-expiration-observations.json`：到期路径交互工具输出的结构化观察；首轮未开启完整 LLDB 转录，此限制未隐藏。
- `final-app-inventory.json`、`final-device-verification.json`、`production-parity-verification.json`、`results-summary.json`：最终安装、空任务状态、生产源码一致性和逐项去重统计。

失败及中断记录仍保留在 `UIRegression`、`UIControlledSmoke`、`AuthorizedUIRegression`、`FinalUnitRegression`、`CorrectedUnitRegression`、`OwnedSystemDeletionUI` 等结果包中。包含个人图库或权限弹窗的原始诊断和状态文件仅保留本机，不作为公开截图或分享素材。
