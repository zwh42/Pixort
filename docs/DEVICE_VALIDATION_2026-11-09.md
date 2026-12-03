# 2026-11-09 真机完整回归

设备：iPhone 12，iOS 27.0.1，有线连接，开发者模式已开启。

使用当前生产源码、同一 scheme 和全部 XCTest，生成隔离的测试工程 `build/DeviceValidation20261109/PhotoOrganize.xcodeproj`，App 标识为 `com.photoorganize.prototype.devicevalidation`。没有覆盖、卸载或重置原 App `com.photoorganize.prototype`。测试截图可能含系统界面，仅保存本机证据，不作为公开交付素材。

## 本轮行为调整

用户明确要求移除设置中的示例图库。现已移除公开演示入口，旧记录即使保存了主动演示偏好，正常启动也进入系统相册。示例数据仅供 Debug 自动化夹具，UI 测试通过独立环境标记保留跨重启的夹具状态；Release 不接受相关参数或环境标记。

已核对 Release 可执行文件不包含 `PIXORT_DEMO_FIXTURES`、`--reset-demo`、`--offline-demo`、`--reset-system`。设置源码不含「体验演示图库」「重置演示」入口。

## 执行与证据

- 第一轮真机单元测试 79 项通过、2 项 opt-in 跳过；用户提出删除演示入口后主动中断旧版 UI 测试，不将其计为最终版本验证。
- 最终版本单元测试 80 项通过、2 项 opt-in 跳过，包含新增的旧演示偏好正常启动迁移。
- `build/DeviceValidation20261109/final-full-tests.log` 和 `FinalFullSuite.xcresult`：最终全套真机回归。
- `build/DeviceValidation20261109/release-build.log`：真机 Release 签名构建通过。
- 一万条不同坐标离线地名测试的用时来自 Debug 单元测试，不是实际图库滚动/扫描性能。

真实图库与联网服务测试为显式 opt-in 项，本轮已在机主授权后补齐并通过。系统真实删除成功/取消、实际飞行模式和万张个人图库的持续滚动不属于现有自动化套件，不能把演示流程通过描述成这些场景已通过。


## 当前汇总

去重并以修复后的定向复测结果覆盖同名用例：**98 项通过（82 项单元/服务测试 + 16 项 UI 测试）、0 项仍失败、0 项仍跳过**。分阶段执行并复测，非首次运行零失败。

- 完整运行 82 项单元测试和 16 项界面测试；隐私政策用例因仍检查旧品牌标题产生两处断言失败，其余常规用例通过。旧策略的「拒绝后使用演示」文案也已同步移除。
- 真机 Release 定向复测 2 项通过：修正后的双语隐私政策；首次系统授权、拒绝后重启、设置页没有演示/重置/离线演示开关。
- 显式启用 Apple 地名服务测试通过，使用深圳、上海、北京三组公开坐标，不涉及个人照片位置。
- 用户在手机上明确完成测试 App 授权后，PhotoKit 两张文字夹具测试通过（6.577 秒），真实图库 UI 只读测试通过（111.366 秒）。仅对明确的两张夹具进行设备元数据扫描，型号筛选恰好一张；重启后缓存型号和筛选数量保持一致。首次等待图库就绪约 6.17 秒，不作为完整启动或滚动性能结论。
- 新建两张标有 `KACHA TEST PHOTO / Safe to delete` 的文字测试图片及专用测试相册，保留用于后续验收。未删除或修改已有个人照片。
- Release 主产物以正式优化配置签名构建。Release UI 验证额外设置 `ENABLE_TESTABILITY=YES` 供 XCTest 编译，未启用 DEBUG。

证据：`ReleaseEntryPrivacy.xcresult`、`release-entry-privacy-tests.log`、`Geocoder.xcresult`、`geocoder-tests.log`、`results-summary.json`。均位于 `build/DeviceValidation20261109/`。

原 App 的标识和版本在测试前后相同，核对结果为 `original-app-preserved.json`；独立测试版未覆盖原 App。


## 真实图库阶段的修正与保留证据

1. 首次授权确认后，系统对测试版仍返回未授权，因此夹具测试跳过；用户从当前打开的独立测试版再次进入设置并确认真实照片数量后，夹具测试通过。
2. 原真实图库 UI 用例只等待「系统相册」标题，可能点击尚未就绪的灰色整理按钮；补充按钮可用条件后继续。
3. 原用例连续五次下滑，把来源筛选弹窗误收起；改为在筛选列表内滚动到目标可见立即停止，重启后同样等待读取完成。没有通过放宽两张夹具/一张型号匹配的断言来通过测试。
4. 首次失败记录 `RealLibraryUI.xcresult`、`RealLibraryUIReady.xcresult` 保留。最终通过记录 `PhotoKitFixturesAuthorized.xcresult`、`RealLibraryUIFinal.xcresult` 及对应日志位于 `build/DeviceValidation20261109/`。

本轮执行的是全部现有自动化用例，并补齐其 opt-in 项。没有宣称真实系统删除成功/取消、实际飞行模式、iCloud 大资源失败重试和长时间个人图库滚动已通过；这些仍需要专门的真机验收用例。


测试结束后，隔离的 Release 0.3.0（5）覆盖安装到测试标识并不带测试参数正常启动，见 `final-release-install.json`、`final-normal-launch.json`。原 App 0.3.0（3）保留；安装记录见 `installed-app-verification.json`。没有上传或提交 App Store。
