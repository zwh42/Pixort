# Kacha v1.2 验证记录

日期：2026-09-21。对应原型 0.2.0，中英双语与极简界面改版。

本轮完成当前原型的自动回归和关键流程实操。自动 UI 测试及本轮删除操作只处理演示样例，没有删除用户真实照片；下表不能视为真实 iCloud 飞行模式或上线验收通过。

## 结果

| 层级 | 结果 | 证据 |
|---|---|---|
| iOS 构建＋XCTest | 32 通过，0 失败，0 跳过；58.2 秒 | `build/kacha-test-results.json`、Xcode xcresult |
| 领域与离线单测 | 上述 32 项中包含 13 项领域＋10 项离线测试 | `PhotoOrganizeTests/DomainTests.swift`、`OfflineReviewTests.swift` |
| 原生本地化 | 上述 32 项中包含 7 项本地化测试 | `PhotoOrganizeTests/LocalizationTests.swift` |
| 原生 UI 自动化 | 上述 32 项中包含 2 项完整 UI 路径 | `PhotoOrganizeUITests/KachaFlowTests.swift` |
| 网页逻辑回归 | 51 项断言通过；中英文生成脚本、JS 语法检查通过 | `scripts/test_web.cjs`、`build/web-tests-v1.2.log` |
| 浏览器实际操作 | 中英切换、双模式、离线恢复、失败取消、明确子集处理、320/375 px 页面检查通过 | 下方操作记录 |

网页 51 项是在 Node VM 中使用最小 DOM 替身运行真实生成代码，验证逻辑与渲染字符串；它们不是 51 个真实浏览器端到端测试。浏览器实际操作另行执行。

测试环境：专用 iPhone 17 Pro 模拟器，iOS 26.5，UDID `5624E2AB-A97C-4591-AA6F-F51F404675EC`。本次通过 XcodeBuildMCP 完成实际 iOS 构建与测试；旧版验证记录中的工具链阻塞不再代表本轮结果。产品最低版本仍为 iOS 17，本轮未覆盖所有受支持 iOS 版本。

## 覆盖场景

### 原生自动验证

- 日期首尾、夏令时、地点半径、无定位、分类交集、单成员分组剔除。
- 决定不得越出当前范围；撤销、批量恢复、保存再读取；删除结果只应用于待删项。
- 跨任务待复核、旧数据迁移、照片来源隔离、失败及未知结果保留、权限减少后不误删、网络抖动去重。
- 中英文资源键及占位符一致；系统语言回退、单复数、旧持久化消息显示、安全参数插值、分析理由、地理范围名称随语言显示。
- 英文＋最大辅助字号：从首页选择滑动模式、开始整理、标记待删，进入复核并验证处理按钮可点击。
- 演示离线选择「稍后」和「待删」，切换中文后仍有两项；杀进程后英文重开，显示复核提示，进入清单时两项均未勾选、处理按钮不可用。

### 实际操作

| 平台 | 场景 | 观察到的结果 |
|---|---|---|
| 原生 | 英文设置、日期范围、滑动标记、撤销 | 英文界面和日期正确；撤销还原决定 |
| 原生 | 英文演示删除失败，然后重新确认处理 | 英文错误可读，失败保留；再次处理仅移除选定样例 |
| 浏览器 | 英文选择保留／待删／稍后，切换中文与批量 | 当前进度、照片、模式内选择保留 |
| 浏览器 | 相似组比较 | 可观察 Live／静态差异提示，允许保留多张 |
| 浏览器 | 离线保存三项、刷新、再模拟联网 | 离线不弹联网提示；联网优先显示三项复核，默认全部未勾选 |
| 浏览器 | 只选一项，模拟失败，取消，再确认 | 失败与取消保留三项；最终只移除一张，其余两项仍在，处理按钮恢复禁用 |
| 浏览器 | 375 px 中英文工作区；320 px 英文首页、清单及弹窗 | 页面可滚动，未见横向内容溢出，预览图片加载正常 |
| 浏览器 | 完成后的控制台 | 本轮测试页未捕获 warning/error |

测试页使用 `localhost:8766`，与用户已有的 `127.0.0.1:8766` 来源隔离。用户原有三项待复核记录保留，没有重置。原生自动测试使用独立演示状态；最终恢复中文首页。

## 本轮发现并修复

1. 英文最大辅助字号使工作区底部文案挤占操作空间：底栏改用短文案，动作改为纵排，复跑 UI 测试通过。
2. 单张详情／比较窗口可能覆盖整组待删确认：确认出现时停止重开详情；中英文均新增逻辑回归。
3. 数量词及长说明出现机械拼接：补完整英文句子和带修饰词的单复数处理。
4. 默认地理范围名称在创建时翻译会随数据固定语言：保存稳定键，在显示时转换。
5. 删除按钮禁用时仍呈红色：修正 CSS 优先级，并为最终资源加版本，避免旧样式缓存。

## 复现

在专用模拟器中选择 `PhotoOrganize` scheme 执行 Test；`PhotoOrganizeUITests` 会重置演示数据。命令行示例：

```sh
xcodebuild test -project PhotoOrganize.xcodeproj -scheme PhotoOrganize -destination 'platform=iOS Simulator,id=YOUR_TEST_SIMULATOR_UDID' -derivedDataPath build/DerivedData
python3 scripts/build_web_locales.py
node --check prototype/app.zh.js
node --check prototype/app.en.js
node scripts/test_web.cjs
```

不依赖模拟器的领域／本地化测试可用 `swift test --scratch-path build/SwiftPM`。本轮最终计数以上方真实 iOS XCTest 结果为准。旧 `scripts/simulator_smoke.py` 对应 v1.0 界面，不作为 v1.2 验收依据。

原始结果包：`~/Library/Developer/XcodeBuildMCP/workspaces/photo_organize-3670cb7c6744/result-bundles/test_sim_2026-09-21T14-50-32-077Z_pid15525_f7dd012c.xcresult`。

截图：[英文辅助大字号复核](screenshots/kacha-large-text-en.png)、[恢复后默认未选中](screenshots/kacha-recovered-en.png)。完整附件清单在 `build/ui-test-v1.2/manifest.json`。

## 尚需真机或专项验证

- iCloud 优化存储下，飞行模式冷启动、仅缩略图／无预览资产、真实 Live Photo 和视频资源组合，以及联网后的系统删除结果。
- 真机完整／有限／撤销照片权限、其他设备修改图库后的同步与对账；本轮模型测试不代替这些系统集成验证。
- 万级图库的耗时、内存、电量、低空间缓存压力与相似算法误判率。
- 完整 VoiceOver 焦点与朗读、Reduce Motion 实操、所有页面最大字号、iOS 17 到当前版本和更多屏幕尺寸。

网页仍是本地静态原型，没有 Service Worker。演示断网不证明网页可在首次无网络时装载，也不代表真实 PhotoKit 离线能力。
