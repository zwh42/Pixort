# 照片整理重构与真机验收

2026 年 12 月 5 日，在 iPhone 12、iOS 27.2.1 上运行了项目的完整原生与界面测试，再按照片授权、样片范围和网络状态分别复测。按用例名称去重，**240 项中 239 项通过**。唯一未通过的用例需要可用的蜂窝套餐。这台手机报告未插入 SIM 卡，关闭 Wi‑Fi 后等待 180 秒，仍无蜂窝网络。[逐项结果](../build/DesignRefactor-20261204/test-case-results.json)

| 测试范围 | 登记用例 | 最终通过 | 验证记录 |
| --- | ---: | ---: | --- |
| 真机原生、存储与 PhotoKit | 211 | 210 | [完整原生回归](../build/DesignRefactor-20261204/NativeRegression.xcresult)、[真机样片和后台取消](../build/DesignRefactor-20261204/CheckedPhotoKit.xcresult)、[蜂窝环境结果](../build/DesignRefactor-20261204/CellularVerified.xcresult) |
| 真机界面 | 29 | 29 | [首轮全量](../build/DesignRefactor-20261204/UIFull.xcresult)、[三个失败用例的复测](../build/DesignRefactor-20261204/UIRegressionRetry.xcresult) |
| 本机 Swift 包，单独计数 | 100 | 100 | [Swift 测试日志](../build/DesignRefactor-20261204/SwiftFinal.log) |

测试使用独立签名的测试 App 与独立存档。用于最终复测的产品 Swift 源文件与工作区逐个一致。产品项目的 iOS Release 构建也已通过。[Release 构建日志](../build/DesignRefactor-20261204/ReleaseBuild.log)

## 代码改动与对应行为

- **相似组选片。** 将“哪些可以待删、哪些应保留或暂缓”收进同一个选择模型。按钮上的数量、整组确认框和最终保存共用同一份决定。确认期间如果切换任务、权限或选择发生变化，存储层会校验当前状态，过期决定无法覆盖新选择。真机覆盖了保留两张、跳过一组、只复核一张，以及云端图看不清时暂缓。[选择模型](../PhotoOrganize/Domain/SimilarGroupSelection.swift)
- **保存与撤销。** 单张决定、成组保存和撤销通过同一入口更新任务、待删清单与历史。整组选择对应一次撤销，写入失败时三处状态一起回滚。跨轮次保留与待删有独立用例验证。[存储实现](../PhotoOrganize/App/AppStore.swift)
- **随机整理。** 把按浏览时间降权和整组抽样集中在组轮次规划器。当天刚看过的照片权重为 0.25，随时间恢复，14 天达到 1。同一随机种子得到相同次序，重叠相似组整体入选，已明确保留的成员可以作为比对参照。[抽样规则](../PhotoOrganize/Domain/OrganizeHistory.swift) [抽样回归](../PhotoOrganizeTests/SmallRoundTests.swift)

重构采用书中“信息隐藏”和“深模块”的思路。今后调整选片规则，修改点集中在计算决定的模型，页面只负责显示结果和传递用户意图。[作者的第二版节选](https://web.stanford.edu/~ouster/cgi-bin/aposd2ndEdExtract.pdf)

## 真机观察

| 场景 | 实测结果 |
| --- | --- |
| 真实图库启动与滚动 | 图库共 17,152 项。首批内容在 0.83 秒返回，完整索引耗时 4.52 秒。边分析边滚动记录了 649 帧，P95 帧间隔 16.72 毫秒，超过 33.5 毫秒的帧为 0。[性能记录](../build/DesignRefactor-20261204/real_scope_scroll_completed.json) [启动记录](../build/DesignRefactor-20261204/display_performance_completed.json) |
| 缓存与实况照片 | 恢复后，已完成样本的原件和视觉特征重读次数均为 0。本地实况照片由系统播放器实际开始播放。[只读真机用例](../build/DesignRefactor-20261204/RealReadOnly.xcresult) |
| 系统删除 | 用一次性标记图依次测试取消和确认，再通过 PhotoKit 核对被移除的标识与其余 6 张识别样片。每次删除入口只接收该轮的测试图。[系统交互](../build/DesignRefactor-20261204/OwnedDeleteUI.xcresult) [删除后核对](../build/DesignRefactor-20261204/CheckedDelete.xcresult) |
| 真实 Wi‑Fi 与离线恢复 | Wi‑Fi 下载 2,113,494 字节原件，期间可继续整理。实际关闭 Wi‑Fi 后保存“保留”和“稍后”，重新接入 Wi‑Fi 后，顺序、决定及待复核记录均通过核对。[原件下载](../build/DesignRefactor-20261204/WiFiCompare.xcresult) [离线与恢复](../build/DesignRefactor-20261204/OfflineVerified.xcresult) |
| 有限照片授权 | 第一次按屏幕坐标选择时，系统网格仍在重排，读回标识揭示选中了另一项。该次只读，随后重置了授权。最终等待网格稳定，系统只向测试 App 开放一张自建二维码图，其标识、文件名和图像内容均已核对。测试结束后已恢复原有完整照片授权，并删除了这张临时测试图。[样片清理核对](../build/DesignRefactor-20261204/ValidateMarkerCleanup.xcresult) [有限授权实测](../build/DesignRefactor-20261204/LimitedVisualProof.xcresult) [授权恢复](../build/DesignRefactor-20261204/RestoreVisualProof.xcresult) |
| 真实蜂窝下载 | 已运行用例，因设备没有可用 SIM 卡而停在联网前置条件。受控蜂窝网络下的拒绝、允许和重复确认流程通过了原生与界面测试。Wi‑Fi 已恢复。[硬件状态](../build/DesignRefactor-20261204/cellular-hardware.json) [蜂窝用例](../build/DesignRefactor-20261204/CellularVerified.xcresult) |

## 复测时修正的测试前提

旧清单中的 6 张固定样片当时仅有 4 张可读取。准备逻辑现在会复用可读取的样片，只在完整授权下补建缺失项。一次性删除样图将唯一标记写入像素，避免系统复用旧图资源。真实下载测试在测试索引里为同一云端原件提供一个比对项，使生产分析器确实走到需要验证原件的分支，实际传输使用 PhotoKit。

首轮 3 个界面用例涉及大图库筛选与截图稳定性。复测按固定相簿标识选样片，等待异步计数完成，滚动方向根据控件位置确定。截图稳定性现在比较应用内容区域的像素变化，排除系统栏和编码差异。这 3 项均已在同一台 iPhone 上通过。
