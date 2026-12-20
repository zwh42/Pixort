# 按内容和照片类型选择整理范围

2026-11-13。本地实现，尚未发布或覆盖安装到用户手机。

平台补充：用户允许提高最低系统版本，当前工程已改为最低 iOS 18。下文 iOS 17 的 API 可用性与当时构建记录仍按原验证时间保留；这次仅提高部署基线，未更换模型、阈值或缓存版本。新版 Swift Vision 自 iOS 18 可用，参见 [ClassifyImageRequest](https://developer.apple.com/documentation/vision/classifyimagerequest)。

## 用户可以选择什么

在「选择范围 → 整理内容」直接选择截图，或展开「按照片内容」选择有人物、未检出人物、猫狗宠物、美食、自然风景、文字资料、待识别照片。「其他照片类型」增加非截图照片、人像模式、全景照片，并保留实况、视频、录屏、连拍。各类显示当前时间、地点、来源等筛选下的数量，可以用滑动或批量开始整理。

类别可以重叠，例如餐桌合影同时属于有人物和美食。未检出人物只包含成功完成识别且没有达到人物阈值的照片；从未分析、不可读取、请求失败或取消的照片属于待识别，不会被当成无人。内容类别仅包含静态照片，实况仅分析静态预览；视频仍有独立类别。

自动内容分类不读取系统人物姓名。用户可在[人物整理](SMART_SORTING_2026-12-20.md)中给人脸命名、手动标记合照和逐张确认相似人脸。手动标记的人物也计入「有人物」。现有相簿筛选仍可使用用户创建或已有可访问相簿。进行中的整理任务固定照片 ID 和已有决定，后台类别变化只影响新任务的范围，不改变当前选择。

## 全网检索与算法选择

查阅了 PhotoKit、Vision 和 Core ML 官方文档，Apple 关于 MobileCLIP/MobileCLIP2 的论文与开源实现，并实际查询系统分类器的标签。选型如下：

| 方法 | 能力与边界 | 本次使用 |
|---|---|---|
| PhotoKit 元数据／智能相簿 | 截图、人像模式、全景、视频等无需模型推断；截图依赖系统标记，不能保证找出所有转存后丢失标记的截图 | 截图／非截图、人像模式、全景直接读系统属性 |
| Vision 人脸框＋人体框 | 人脸检测与上半身检测互补，可识别一些背身／无清晰正脸的画面；不能识别人物姓名 | face revision 3、human revision 2；任一置信度 ≥ 0.6 表示有人物 |
| Vision 动物检测＋通用分类 | 动物请求当前公开标签为 Cat、Dog；通用分类可补充整图猫狗判断 | 动物对象 ≥ 0.7 或 cat/dog 标签 ≥ 0.65，入口明确为猫狗宠物 |
| Vision 通用图像分类 | 系统自带模型，当前 API 可查询标签，部署目标 iOS 17 已支持更高效的 revision 2 | 美食／饮品、自然风景、文档标签；主要阈值 0.55；中等 drink 分数还须高置信度杯具标签佐证 |
| Vision 文字区域检测 | 只检测文字区域，无需保存 OCR 内容；不能确定是不是正式文件、票据或重要资料 | 文档／收据标签，或至少三块足够覆盖的文字区域；类别命名为文字资料 |
| 人物分割／人体姿态 | 可提供逐像素蒙版和骨架，比“是否出现人物”需要的信息更多，计算及存储成本更高 | 本次存在性筛选采用检测框 |
| Core ML 自带／自训练 MobileNet 等 | 可定制标签；需额外模型、训练／校准和随 App 维护权重 | 当前系统 Vision 已能覆盖本轮类别 |
| CLIP、MobileCLIP、MobileCLIP2 | 图文对比支持灵活语义提示，适合以后增加自定义语义搜索；仍需部署权重、提示词与阈值验证 | 保留为后续扩展方向，本次使用系统模型完成固定类别 |

这些阈值是产品启发式，不是 Apple 的准确率承诺。分类用于缩小整理范围，不改变删除确认流程。小样片验证不能代替个人图库、遮挡、小人物、海报、暗光、不同拍摄设备的大规模准确率评估。

### 官方来源

- [PhotoKit 的相簿类型](https://developer.apple.com/documentation/photos/phassetcollectionsubtype)：提供截图、自拍、景深和全景等；`albumSyncedFaces` 定义为从 Mac 同步的人脸组，不等同于 iOS 当前「人物与宠物」姓名及聚类。当前公开 API 文档及已安装 SDK 的 Photos headers 未提供可读取 iOS 人物姓名／聚类的 PHPerson 等接口，因此本次不承诺系统人物联动。
- [截图系统标记](https://developer.apple.com/documentation/photos/phassetmediasubtype/photoscreenshot)。
- [人脸框](https://developer.apple.com/documentation/vision/vndetectfacerectanglesrequest)和[人体框](https://developer.apple.com/documentation/vision/vndetecthumanrectanglesrequest)。
- [猫狗动物检测](https://developer.apple.com/documentation/vision/vnrecognizeanimalsrequest)及其 `supportedIdentifiers()`；本机实际查询结果保存在 `build/vision-animal-identifiers.txt`。
- [通用图像分类](https://developer.apple.com/documentation/vision/vnclassifyimagerequest)、[iOS 17 的 revision 2](https://developer.apple.com/documentation/vision/vnclassifyimagerequestrevision2)、[Vision 与 Core ML 分类](https://developer.apple.com/documentation/coreml/classifying-images-with-vision-and-core-ml)。实际查询的分类标签见 `build/vision-content-identifiers.txt`，映射使用精确标识，不靠相近字符串猜测标签。
- [文字区域检测](https://developer.apple.com/documentation/vision/vndetecttextrectanglesrequest)。
- [人物分割](https://developer.apple.com/documentation/vision/segmenting-and-colorizing-individuals-from-a-surrounding-scene)。
- [MobileCLIP 论文](https://machinelearning.apple.com/research/mobileclip)、[MobileCLIP2 论文](https://machinelearning.apple.com/research/mobileclip2)和[作者开源实现](https://github.com/apple-aiml-research/ml-mobileclip)。
- [Vision 计算设备选择](https://developer.apple.com/documentation/vision/vnrequest/supportedcomputestagedevices)：模拟器显式使用每个请求公开支持的 CPU 计算设备，正式设备让系统选择，不新增 `usesCPUOnly` 弃用调用。

## 缓存和后台行为

- 内容识别使用独立 utility 任务，和原图哈希／相似度分析分开。首次不必等整库原图核对结束才得到内容类别。
- 仅读取本机可用的最长边 768 像素预览，不发起 iCloud 下载，不上传图片。自动分类不保存人脸框、身份向量或识别出的文字。用户另行确认的人物标记会保存名字和可选人脸位置。系统缺少可读预览时保持待识别；既有重复分析可能按用户的网络策略补齐原图，之后可以继续内容识别。
- 逐张原子保存数字分类结果，重启后复用；新增、编辑和尺寸变化失效。收藏、来源标签或地点补充不使内容缓存失效。内容缓存有独立版本，不会清掉已经算好的原图哈希和相似特征。
- 自动分析开关同时控制重复、相似和内容；关闭后仍可手动识别内容。暂停本次内容识别后不自动重启，手动启动或重新开启自动分析可继续。
- 打开 App、照片库变更时补算；接入已有 BGProcessing，系统到期时取消，下次从逐张缓存继续。后台运行时机仍由 iOS 决定。
- 当前失败或缺预览项自动重试间隔为一小时，手动识别和系统后台机会可提前重试；不会在当前任务里循环请求不可读照片。
- 磁盘缓存无法写入时，本轮识别结果仍可用于分类；不改变用户任务／删除进度的保存失败保护。

## 验证与限制

- SwiftPM 原生运行生产 `VisionContentDetector`：95 项通过，0 失败（最终复核日志 `build/content-categories-swift-verified.log`）。真实人物、猫、饮品、草地、山景和自行绘制的文字资料样片测试通过。图片仅放在测试 bundle，来源、CC0／公有领域许可见 `PhotoOrganizeTests/Fixtures/Content/README.md`，没有加入正式 App 资源。
- iOS 单元回归：170 项，7 项跳过，0 失败（`build/ContentCategories-Regression.xcresult`）。包括旧快照迁移、未知不等于无人、类别与已有筛选交集、截图正反筛选、缓存重启／增量／修改失效／取消、读写失败、自动开关、迟到回调，以及任务照片和决定不随分类变化。
- 7 项跳过包含原有 6 项需真机或显式开启的测试，以及 1 项模拟器真实模型准确性测试。当前 iOS 26.5 模拟器的通用分类模型对不同图片给出近乎相同的异常标签，默认计算路径还可能报 Espresso context 错误；CPU 两种配置均复现。相关失败及原始分数保留在 `build/ContentCategories-Algorithms.xcresult`、`build/ContentCategories-Revision2.xcresult`、`build/ContentCategories-ComputeStages.xcresult` 等。没有通过降低所有阈值或更改样片期望掩盖此问题；同一生产算法在原生 macOS 上运行了真实样片断言。

- 中英文 3 项 UI 回归全部通过（`build/ContentCategories-UI.xcresult`）：自动分析／重启恢复、自动开关与手动分析、新类别范围选择。新用例分别选择截图后进入 2 张样例、选择人物后进入 3 张样例，并验证重启继续人物任务。
- 最终定向回归 16 项（1 项上述模拟器限制跳过）及 1 项既有截图选择／操作区可达性 UI 测试通过（`build/ContentCategories-Verified.xcresult`）。截图已从原折叠组提到直接入口，既有 UI 测试随入口位置更新。
- 设备 Release 无签名构建通过（`build/content-categories-release.log`），最低 iOS 17；检查产物不含这些测试样片或外部模型权重。
- 已人工查看中英文分类截图，保留[中文](screenshots/content-categories-zh-Hans.png)和[英文](screenshots/content-categories-en.png)。

真机识别准确率、万张照片的运行耗时和系统后台实际唤醒仍需后续设备验收；本轮未访问用户手机图库。
