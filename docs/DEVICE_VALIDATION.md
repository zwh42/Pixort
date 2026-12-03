# 真机验证记录

## 2026-11-10 小轮次与历史真机回归

iPhone 12 / iOS 27.0.1，独立测试版Release 0.42（6）已安装并正常启动。最终去重119项通过、1项显式联网测试未启用；包含新功能两项UI、真实PhotoKit及真实图库只读回归。修复了批量按钮/缩略图点击边界与自动化滚动，原App保留、测试版原进度还原；详见[本轮记录](DEVICE_VALIDATION_2026-11-10.md)。

2026-09-22 · iPhone 12，iOS 26.6（23G71），数据线连接。区别于已有 iOS 26.5 模拟器结果。

## 2026-11-09 当前版本真机回归

在 iPhone 12 / iOS 27.0.1 上使用隔离测试 App，验证相册授权、取消公开演示入口、A 方案、批量选择与完整既有测试。当前汇总和待补项目见 [本轮记录](DEVICE_VALIDATION_2026-11-09.md)。

## 极简体验改版真机验收 · 2026-09-25

新版已完成 72 项单元测试及 11 项 UI 测试，合计 **83 项通过、3 项可选集成测试跳过**。覆盖深浅色、大字号、固定照片操作、撤销与恢复、地点和来源筛选；深色开始按钮包含中英及可用／禁用状态的截图 OCR。中断的来源流程恢复有线连接后定向复测通过。

Release 0.3.0（2）已覆盖安装并正常启动，测试前原进度及偏好已恢复，真机回读与备份逐字节一致。未改动系统照片。详见 [本轮真机验证与证据](DEVICE_EXPERIENCE_VALIDATION.md)。

## 深色开始按钮修复 · 2026-09-23

已修复“选择范围”页“开始整理”按钮在深色模式下白底白字的问题，同样配色的“查看并处理”一并修正。新增截图文字识别 UI 用例在 iPhone 12 上通过，覆盖深浅色、中英文及可用／禁用共 8 种组合；详见 [外观验证增量](APPEARANCE_VALIDATION.md)。

已覆盖安装修复后的 Release 版并正常启动，版本仍为 0.3.0（2）。测试前重新备份最新进度及外观偏好，测试后恢复并回读核验两份文件逐字节一致，没有修改系统照片。证据：`build/DeviceScopeButton-20260923.xcresult`、[测试日志](../build/device-scope-tests.log)、[安装记录](../build/device-scope-release-install.json)、[恢复校验](../build/device-scope-restore-verification.json)、[正常启动](../build/device-scope-final-launch.json)。

## 离线省市地名库真机增量 · 2026-09-23

已把包含离线地名库的最新版覆盖安装到同一台 iPhone 12，保留 Bundle ID `com.photoorganize.prototype` 和版本 **0.3.0（2）**。使用现有开发签名，`asc xcode build` 的 Release 构建成功，签名完整性核验通过。安装包内的离线资源 SHA-256 与源码生成物一致，包含 34 个省级、354 个市级区域。

- 真机运行 27 项相关单元测试：26 项通过，1 项显式联网测试按默认配置跳过；另 3 项 UI 测试全部通过。合计 **29 项通过、1 项跳过、0 失败**。
- 单元测试覆盖 34 个省级代表坐标、市级识别、边界回退、未知坐标、缓存优先级、省市名称兼容，以及中文／英文／拼音／模糊搜索与双语资源。
- UI 测试覆盖真实离线库对演示坐标的省市匹配、`zhejiang`／`hangzhou` 计数、英文搜索、未知地点、应用／清除，以及离线双语隐私页面；没有地图控件。
- 一万条不同深圳坐标在 iPhone 12 的 Debug 测试中为 **6.93 秒**。这不是 Release 全图库性能结论，也没有用实际飞行模式验证系统网络状态。
- 安装和测试前暂停应用，将已有整理状态和偏好备份到本机临时目录。UI 测试结束后装回 Release 版并恢复两份文件，回读校验均与备份逐字节一致；未卸载应用，没有创建、修改或删除系统照片。
- 最后不带测试参数正常启动成功，真机应用列表确认版本 0.3.0（2）。本轮功能断言使用可控坐标和演示图片，没有对用户个人图库逐张核实地名准确率。

证据：[Release 构建结果](../build/device-offline-asc-build.json)、[真机测试日志](../build/device-offline-tests.log)、`build/DeviceOfflinePlaces-20260923.xcresult`、[最终安装记录](../build/device-offline-release-install.json)、[进度恢复校验](../build/device-offline-restore-verification.json)、[正常启动记录](../build/device-offline-final-launch.json)。原始进度备份只保存在本机临时目录，项目验证记录只包含文件大小与校验摘要。

## 正式图标安装增量：0.3.0（2）

2026-09-22 用户确认采用 KaCha 字标图标后，已将批准的 1024 × 1024 不透明 PNG 接入 AppIcon。同步更新项目定义与 Xcode 工程的构建号为 2，保留 Bundle ID `com.photoorganize.prototype`。

- 通过 Homebrew 安装 `asc 5.3.4`，使用 `asc xcode build` 与独立的 `build/AscDeviceDerivedData` 构建 Release 配置，成功；沿用现有 Apple Development 签名。代码签名完整性核验通过。
- 批准原图与 AppIcon 的 SHA-256 一致；已检查构建产物中的 120 × 120 桌面图标，确认包含 KaCha 字标。
- 已覆盖安装到 iPhone 12，真机查询显示 **0.3.0（2）**。安装后系统分配了新的数据容器路径；已通过只读文件列表确认 `state-v2.json` 与原有 `device-test-fixtures.json` 仍在，后者的修改时间为安装前的 21:45。没有卸载应用或清空数据。
- 正常启动成功，随后查询确认应用进程在运行。本轮未执行图库操作或功能回归，发布前功能验收由用户继续进行。
- 此产物为开发签名的真机 Release 测试版；没有上传 TestFlight 或提交 App Store。

证据：[asc 构建结果](../build/device-icon-asc-build.json)、[构建日志](../build/device-icon-asc-build.log)、[安装记录](../build/device-icon-install.json)、[启动记录](../build/device-icon-launch.json)、[保留的状态文件](../build/device-icon-retained-files.json)、[核验摘要](../build/device-icon-verification.json)。

## 已完成

| 检查 | 实际结果 |
|---|---|
| 配对、开发者模式、开发签名 | 成功，使用 Xcode 已配置的个人开发团队及开发证书 |
| 安装与启动 | Bundle ID `com.photoorganize.prototype`，版本 0.3.0（1），原生 App 已运行 |
| 现有单元测试 | 53 项通过，0 断言失败；包含 13 项来源筛选测试、ImageIO JPEG／HEIC 夹具、持久化／保护／离线／双语测试 |
| 现有 UI 回归 | 6 项通过，0 失败，约 214 秒；外观／重启、大字体、离线选择／语言、隐私政策、保护及解除、来源筛选／批量标签／重启 |
| 实际照片授权 | 机主授权已生效；PhotoKit 返回 `.authorized`，App 未代替机主确认权限 |
| 新增 PhotoKit 集成测试 | 1 项通过，约 1.5 秒；实际保存、读取两张 JPEG，验证 TIFF Make／Model、无型号状态、相册成员及领域筛选 |
| 新增真实图库 UI 测试 | 1 项通过，首次约 102 秒；选择测试相册、按需读取、按型号筛选、杀进程重启后型号及数量一致。补强“相册恰好两张／筛选恰好一张”的约束后复跑约 98 秒通过 |
| 最终新增测试复跑 | 2 项通过，0 失败、0 跳过；复用原有测试照片，未重复创建 |

累计 **61 个不同用例在真机通过**（既有 53 单元＋6 UI，另加 1 PhotoKit 集成＋1 真实图库 UI），分次执行。既有 UI 用演示图库；新增两项走真实 PhotoKit，但样本为可控 JPEG，不代表所有照片格式、网络状态和权限组合均已验收。

本轮改动为新增显式开启的真机测试与验证文档，没有修改生产功能代码。

## 测试照片与数据边界

- 创建专用系统相册 **`Kacha Test Photos (safe to delete)`**，内有两张白底文字图片，均标有 `KACHA TEST PHOTO / Safe to delete`。
- 第一张携带人为指定的 `Make=Kacha`、`Model=Test Camera`；第二张不含拍摄设备字段。这些值是测试数据，不表示真实拍摄设备。
- 两张图片及相册保留在手机上，方便继续验收；它们遵循用户系统相册的正常同步设置。没有修改或删除任何原有照片，也没有执行真实删除测试。
- 测试清单保存在 App 容器 `Application Support/PhotoOrganize/device-test-fixtures.json`；后续运行复用已有两张图片。若清单丢失或任一图片不再可访问，测试会创建新一组，不会搜索或删除旧图。
- UI 测试进入清理前的范围设置，未进入逐张整理或删除页面，不写来源标签；只更新 App 内的设备索引。
- 本地读取使用生产服务，`isNetworkAccessAllowed = false`；没有为索引主动下载 iCloud 原图。

## 首次尝试与未通过项

保留失败证据，不将其改写为一次全通过：

1. 首轮 53 项单元通过，但 UI 自动化初始化超时。机主完成手机端自动化确认后，6 项 UI 重跑通过。
2. 首次真实图库 UI 测试在照片授权弹窗等待 180 秒超时，尚未扫描；随后机主确认已授权。
3. 授权后的初次读取进入每轮最多 200 项的范围，120 秒测试等待内未完成；暂停后保存 **122 条**结果：101 条 `needsResource`（本地资源不可用）、20 条 `noMetadata`、1 条 `unsupported`（视频），0 条已识别型号。因此“及时完成”和“发现型号”断言失败，不能据此证明型号解析有误或完整扫描已完成。
4. 改用两张明确的本地测试图片后，实际 PhotoKit 服务及界面链路通过。大范围扫描的耗时原因尚未做性能剖析，不能宣称大图库性能已达标。

122 条状态统计来自暂停后保存的设备快照。项目仅保存汇总数字，不附个人照片 ID、内容或完整图库快照。

## 复现方式

两个测试均默认跳过，常规模拟器／CI 不创建测试图片或访问真实图库。仅在机主授权且指定真实测试设备时显式开启，先运行夹具准备，再运行只读 UI：

```sh
TEST_RUNNER_KACHA_DEVICE_FIXTURES=1 \
TEST_RUNNER_KACHA_REAL_PHOTO_READONLY=1 \
xcodebuild -project PhotoOrganize.xcodeproj -scheme PhotoOrganize \
  -configuration Debug -destination 'id=YOUR_TEST_DEVICE_UDID' \
  -derivedDataPath build/DeviceDerivedData \
  -allowProvisioningUpdates DEVELOPMENT_TEAM=YOUR_TEAM_ID \
  -parallel-testing-enabled NO \
  -only-testing:PhotoOrganizeTests/SourceFilterTests/testOptInDevicePhotoKitFixtures \
  -only-testing:PhotoOrganizeUITests/KachaFlowTests/testOptInRealLibraryLocalMetadata test
```

UI 测试先验证测试相册恰好两张，否则直接停止，避免扩大读取范围；型号筛选必须恰好一张。真实相册成员的断言在完整权限下验证；有限权限下的相册可见性仍需要单独验收。

## 仍待验收

- 实际飞行模式、恢复联网后优先复核、云端资源请求失败与重试。
- 真实拍摄的 HEIC／RAW／Live 原件、编辑版本、Live 动态与音频。ImageIO 内存 HEIC 夹具通过不等于实际 PhotoKit HEIC 全流程通过。
- 有限权限缩减、后台恢复、系统相册增删同步的组合场景。
- 系统删除弹窗取消／成功、最近删除与空间释放；只使用明确可移除的测试照片。
- 万级图库性能、内存及扫描响应；来源 App 的真实保存样本（微信／飞书等）。当前没有自动渠道识别或准确率结论。

## 本地证据

- [签名构建日志](../build/device-build.log)
- [首次真机回归日志](../build/device-regression.log)及[摘要](../build/device-regression-summary.json)；`build/DeviceRegression-20260922.xcresult`
- [成功 UI 重跑日志](../build/device-ui-retry.log)及[摘要](../build/device-ui-retry-summary.json)；`build/DeviceUI-20260922-Retry.xcresult`
- [授权前等待超时日志](../build/device-photokit.log)及[摘要](../build/device-photokit-summary.json)；`build/DevicePhotoKit-20260922.xcresult`
- [授权后大范围读取日志](../build/device-photokit-authorized.log)、[失败摘要](../build/device-photokit-authorized-summary.json)、[暂停后的状态汇总](../build/device-metadata-paused-summary.json)；`build/DevicePhotoKit-20260922-Authorized.xcresult`
- [PhotoKit 夹具测试日志](../build/device-fixtures.log)及[摘要](../build/device-fixtures-summary.json)；`build/DeviceFixtures-20260922.xcresult`
- [首次成功的真实图库 UI 日志](../build/device-photokit-fixtures.log)及[摘要](../build/device-photokit-fixtures-summary.json)；`build/DevicePhotoKit-20260922-Fixtures.xcresult`
- [最终两项测试复跑日志](../build/device-photokit-final.log)及[摘要](../build/device-photokit-final-summary.json)；`build/DevicePhotoKit-20260922-Final.xcresult`

设备截图可能包含系统通知或相册权限预览，因此不加入项目文档或交付截图。
