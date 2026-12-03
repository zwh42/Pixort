# 平台基线：iOS 18

2026-11-13，经用户允许提高最低系统版本，将 App 从 iOS 17.0 调整为 iOS 18.0。此变更尚未发布。

- `project.yml` 是工程配置来源，最低部署版本统一为 18.0；已重新生成 Xcode 工程。
- App、单元测试和 UI 测试三个 target 的有效设置均已检查为 18.0。
- Swift Package 显式声明 iOS 18.0；原有 macOS 14 核心模型测试支持继续保留。
- 识别模型、阈值、已有缓存版本和整理记录格式没有随部署版本改变。

选择 iOS 18 是为了能直接使用新一代 Swift Vision API，同时保留较广的系统覆盖。[Apple 的 ClassifyImageRequest](https://developer.apple.com/documentation/vision/classifyimagerequest) 自 iOS 18 / macOS 15 可用。现有识别使用的 VN 系列公开接口仍可运行；本次没有把基线变更描述为算法准确率提升。

[iOS 26 的 BGContinuedProcessingTask](https://developer.apple.com/documentation/backgroundtasks/bgcontinuedprocessingtask) 可以支持用户在前台发起、切到后台继续的任务；此类功能可按系统版本使用，并不要求所有用户的最低系统版本都设为 26。本次仍使用已经接入的 BGProcessing 调度和逐张缓存。

## 本轮检查

- Release 设备构建通过：`build/ios18-baseline-release.log`。
- Release App 产物 Info.plist 的 `MinimumOSVersion` 确认为 18.0。
- `swift package dump-package` 确认 iOS 18.0 / macOS 14.0，记录于 `build/ios18-baseline-package.json`。
- 在新建的 iPhone 16 / iOS 18.5 测试模拟器运行分类逻辑，7 项通过；不访问用户手机或个人相册。

首轮 UI 用例发现自动化把部分位于固定底栏后方的截图分类按钮误判为可点击，因而没有选中类别。已修改测试点击辅助方法：范围行和分类行均先滚动到固定底栏上方，并增加已选中状态断言，保留照片数量断言。

修正后，同一 iOS 18.5 模拟器的中英文截图／人物分类 → 开始整理 → 重启继续流程全部通过（`build/iOS18Compatibility-Verified.xcresult`，`build/ios18-baseline-tests-verified.log`）。原始失败结果保留于 `build/iOS18Compatibility.xcresult`。
