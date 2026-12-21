# Pixort iOS 代码结构

从 `App/PhotoOrganizeApp.swift` 进入应用。前台界面与后台任务通过 `PhotoAppRuntime.store()` 等待同一次恢复，避免并发读写同一份快照。浏览器原型位于 `prototype/`，有独立的状态和测试。

## 依赖方向

```text
App ────────► Views ───────► Application
 │                               │
 └───────────────────────────────┤
                                 ▼
                              Services
                                 │
                                 ▼
                             CoreSupport
                                 │
                                 ▼
                               Domain
```

上层可以直接使用下层的值类型。界面还会使用外观设置、公开的支持信息和只读媒体接口。iOS 工程保留单个应用 target，SwiftPM 将 Domain 和 CoreSupport 编入同一个库。目录划分不提供 Swift 模块级访问控制，`scripts/check_layers.sh` 会分别编译各层及其下层，检查反向依赖。

| 要修改的行为 | 从哪里开始 |
|---|---|
| 启动、前后台切换、系统任务注册 | `App/PhotoOrganizeApp.swift`、`App/PhotoAppRuntime.swift` |
| 首页卡片、详情、复核、筛选 | `Views/Home`、`Views/Photo`、`Views/Review`、`Views/Scope` |
| 组织一次整理、撤销、确认删除 | `Application/AppStore+Rounds.swift`、`AppStore+Review.swift`、`AppStore+Deletion.swift` |
| 扫描调度、流量确认、进度展示 | `Application/AppStore+Analysis.swift`、`AnalysisDownloadConsent.swift`、`AnalysisProgress.swift` |
| 系统图库读写、相册归档 | `Services/PhotoLibraryAccess.swift`、`Services/PhotoLibraryService.swift` |
| 资源提取、视觉匹配、批次分析 | `Services/Analysis/` |
| 可在 macOS 测试的磁盘缓存和 Vision 分类 | `CoreSupport/` |
| 过滤、分组、保护、历史、持久化数据结构 | `Domain/` |

## 修改时需要保留的行为

### 滑动与复核

1. `AppStore` 在主线程检查来源和当前任务。`ReviewTransaction` 对会话、待复核清单和历史的值副本应用修改。单张滑动传入变更的 ID，批量编辑按本轮候选集更新。
2. `commitReview` 同步保存核心快照。写入失败时恢复三份状态，成功后才启动预览缓存任务。全局复核不能把其他轮次继承的待删项自动算成本轮选择。
3. `DeletionPlan` 用当前可访问的资源、用户选择、保护清单和待删意图重新计算提交范围。确认前先持久化 `submitting`。只有图库返回成功才应用删除结果。取消时保留选择，进程中断后的未知结果须再次复核。

### 图库与分析

- `AppStore+Library` 从注入的 `PhotoLibraryAccess` 加载图库，在主线程之外计算 `LibraryDiff`。切换来源或发生新刷新时丢弃旧结果。计算期间若索引或保护状态变化，使用最新值重新核对。
- `PhotoAnalyzer` 驱动增量批次，`PhotoKitAnalysisResources` 读取资源，`SimilarityClusterer` 处理时间块内的视觉匹配，`PhotoGrouping` 负责去重、排序和建议保留项。已核实的重复照片优先于相似分组。
- 同次扫描的并发下载共享一次流量决策。取消、切换网络或进入后台时必须释放等待中的请求。后台任务不能弹出授权对话框。
- `AppPersistence` 管理核心 JSON 和可重建的索引文件。变更快照字段时应保留旧数据迁移路径，并覆盖无法读取、写入失败和重启恢复。

## 本地验证

在项目根目录执行。新增或移动 Swift 文件后，先通过 XcodeGen 同步工程并提交生成的工程文件。

```sh
xcodegen generate --spec project.yml
scripts/check_layers.sh
swift test
xcrun simctl list devices available
```

选用独立的 iOS 27 模拟器，将其设备标识写入环境变量 `SIMULATOR_UDID` 后运行以下命令。UI 用例会重置演示状态。

```sh
xcodebuild test -project PhotoOrganize.xcodeproj -scheme PhotoOrganize \
  -destination "platform=iOS Simulator,id=$SIMULATOR_UDID" \
  -parallel-testing-enabled NO \
  -only-testing:PhotoOrganizeTests \
  -only-testing:PhotoOrganizeUITests/KachaFlowTests/testFirstScreenSwipesAndRestoresWithoutOpeningTools \
  -only-testing:PhotoOrganizeUITests/KachaFlowTests/testHomeReviewFailurePreservesSelectionUntilRetry \
  -only-testing:PhotoOrganizeUITests/KachaFlowTests/testHomeReviewFivePhotosAndShowDeletionSummary \
  -only-testing:PhotoOrganizeUITests/KachaFlowTests/testSimilarAndDuplicatePoolsUseIndividualSwipeDecisions
```

`LayerBoundaryTests` 覆盖无系统副作用的规则。`LibraryTransactionTests` 使用临时文件和替代图库验证写入顺序、系统取消和回滚。真机、真实 iCloud、受限权限和在线地点服务用例有独立前置条件，不能由演示用例推断这些路径的结果。
