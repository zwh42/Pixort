# 图甄 · 验证记录

**2026 年 12 月 27 日**　[离线图册](index.html) · [改版与审稿](README.md) · [竞品与反馈](RESEARCH.md) · [素材](ASSETS.md)

## 在模拟器上检查了什么

在 iOS 27.2 下，使用专用的 iPhone 18 Pro 模拟器走完整个流程，iPhone SE（第 3 代）检查紧凑布局、超大字号与系统授权，iPhone 17 Pro Max 采集中英文商店截图。部署目标仍为 iOS 27.0。

**0.56（25）发布包。** 使用 Xcode 27.3 归档并签名。Apple 验证通过，App Store Connect 已处理完成并标记为 `VALID` 和 `APP_STORE_ELIGIBLE`。上传后核对了整个安装包和 11 个分片的校验值。Apple 返回的 120 像素图标与从签名包解析出的图标逐像素一致。

**商店审核。** 2026 年 12 月 27 日 14:58（北京时间）提交构建 25，发布方式为获批后自动发布。原构建 24 已撤回。提交时仅有一张审核单在排队，商店仍在分发 0.55（19）。iPhone 版覆盖全部 175 个已开通的国家和地区。

简体中文和美式英文各有 8 张 1320 × 2868 像素的截图。逐一核对了商店回传的顺序、尺寸、文件校验值和处理状态。复核截图使用专用模拟器里的样片，停在提交删除之前。预检为 0 个错误、0 个阻断项。两条警告均指向同一个营销地址，独立访问中英文介绍、支持和隐私页，均通过 HTTPS 证书检查并返回 HTTP 200。

| 操作 | 实际观察 |
| --- | --- |
| [首次打开](media/release-welcome.jpg)和[样片撤销](media/release-undo.jpg) | Release 版本在系统尚未决定权限时先显示欢迎页。在练习里加入相册、实际向左滑动标记一张、撤销、退出。返回时仍没有触发系统授权弹窗。 |
| 选择几张照片 | 点击「打开我的相册」后才出现系统请求。模拟器的图库共六项，只选两项。[首页](media/limited-home.jpg)与筛选页只显示可访问的内容。 |
| 改变可见范围 | 在「筛选与工具」用系统选择器从[两张](media/limited.jpg)改到[三张](media/limited-three.jpg)，再撤回两张。画面只剩[一张](media/limited-one.jpg)，缩略图和底部数量同步变化。[清空选择](media/limited-zero.jpg)后回到[欢迎页](media/limited-empty.jpg)，重新选两张，原位置[显示新的封面](media/limited-restored.jpg)。没有增删系统相册里的文件。 |
| [浏览详情](media/detail.jpg)和[看图对照](media/linked.jpg) | 复查完整画幅、全屏、缩放、联动平移、隐藏标注和返回。对照同组、翻看当天时不计入挑片决定。 |
| [复核清单](media/review.jpg) | 网格和列表切换保留勾选。整组待删仍可比较，排除收藏后只去掉对应勾选，确认前单列整组和收藏风险。 |
| [归档](media/album.jpg)和[精选](media/picks.jpg) | 用演示相册验证已有成员防重、连续归档、撤销和手选精选。补入建议不覆盖手选，单张保留项直接勾选。 |
| [中英文](media/english.jpg)与[超大字号](media/xl.jpg) | 在小屏检查主要动作可达性。辅助功能最大字号下欢迎页可滚到两个入口，复核改用[单列](media/xl-review.jpg)。 |
| [换图标](media/icon-picker.jpg) | 经由[设置入口](media/icon-settings.jpg)和欢迎页打开选择器。在 iPhone SE 模拟器安装 Release 应用，依次更换[心迹](media/icon-Ribbon.jpg)、[银盐](media/icon-Lens.jpg)、[眨眨](media/icon-Muse.jpg)、[月岸](media/icon-old.jpg)，最后换回[灯塔](media/icon-Beacon.jpg)。逐一查看[系统确认框](media/icon-switched.jpg)、已安装标志和主屏。切换预览或关闭时系统图标不变。 |
| [预览与字体](media/icon-picker-se.jpg) | 勾选加「当前」与描边区分已使用和正在看。[切换深色](media/icon-picker-dark.jpg)后，图标和预览区背景一起变化。小屏英文 [Keepsake](media/icon-picker-en.jpg) 在选中时仍为一行，辅助功能最大字号采用[纵向列表](media/icon-picker-xxl.jpg)。 |
| [四款图标](images/choices.jpg) | 先看[四款在同一主屏位置的对照](images/on-screen.jpg)，再对比[六种外观](images/six-appearances.jpg)。在同一壁纸和位置用系统「自定义」分别设置[浅色](media/icon-Beacon.jpg)、[深色](media/icon-beacon-dark.jpg)、[透明浅色](media/icon-beacon-clear-light.jpg)、[透明深色](media/icon-beacon-clear-dark.jpg)、[着色浅色](media/icon-beacon-tinted-light.jpg)、[着色深色](media/icon-beacon-tinted-dark.jpg)，完成后还原为默认外观。 |
| [原款月岸](images/icon-pair.jpg) | 对照浅色、深色、着色浅深、透明浅深六种系统外观。分别检查[主屏](media/springboard.jpg)、[小屏原色](media/se-light.jpg)、[深色](media/se-dark.jpg)、[透明](media/se-clear.jpg)、[着色](media/se-tint.jpg)、[小尺寸](images/icon-sizes.jpg)，以及欢迎页、首页和设置页中的独立简化标志。 |

## 在系统删除弹窗处取消

使用专用模拟器的样例风景照。进入 PhotoKit 系统确认界面后选择取消，检查清单保留意图、不会弹出第二个错误框。重新启动后主动打开恢复清单，确认历史待删项目不会自动选中。手动重新勾选后取消操作，最后移出待删，未批准系统删除。

| [恢复提示](media/recovery.jpg) | [重新打开](media/recovered.jpg) | [明确勾选](media/checked.jpg) |
| --- | --- | --- |
| 展示上一次没处理完的项目 | 仍可看到它，默认未勾选 | 用户决定是否再次提交或移出待删 |

## 测试与构建

- 0.56（25）定稿后，重新运行 299 项原生测试和 5 项界面测试。最终 285 项通过，19 项按条件跳过，0 项失败。界面测试覆盖图标选择、授权边界和双语商店截图流程。首次合跑出现超时，拆分复跑后通过。以下两轮完整测试记录属于定稿前的版本，统计分开列出。
- 灯塔定稿前，在图标首次接入后和独立审稿打磨后，各用 iPhone 18 Pro 模拟器跑了一次完整 Xcode 测试。两轮结果一致，每轮 358 项，335 项通过，23 项按条件跳过，零失败，实际重试次数为零。原生测试 299 项中 280 项通过，界面测试 59 项中 55 项通过。两轮的跳过清单完全相同。
- 跳过项包括 8 项实体机 iCloud 测试、6 项实体机样本测试、4 项需要另行启用的真实图库界面测试，以及各 1 项预授权后台分析、临时模拟器相册写入、设备来源样本、联网地点服务和 Vision 内容分类。该模拟器的分类模型为不同图片返回相同标签。本轮没有启用真机样本、联网地名查询或系统实际删除。Vision 的同名图片分类测试在 macOS 的 Swift 测试中通过。
- 用于 iPhone 与模拟器的 Release 均构建成功。默认图标定稿后，重新检查了欢迎页，「灯塔」随图甄名称显示，两个入口都可见，首次打开没有弹出图库授权请求。
- Swift Package 中的 143 个测试通过。脚本 `scripts/check_layers.sh` 逐层编译，核对界面层没有直接操作系统照片库或持久化的调用。中英文资源均通过属性列表检查。两份翻译表各有 915 个键，逐项比对键与格式占位符一致。
- 首稿有七条界面路径失败。修复了结束状态与操作按钮的辅助标识冲突、切换范围确认时取消入口不可见和来源批量标记首次打开为空。又修复了详情全屏时底下仍有另一个缩放按钮。小屏复跑覆盖七条原路径的 21 个界面测试及 4 个原生测试，全部通过。
- 新增 3 条图标测试，分别核对主图标与备用名称的映射、深浅两组预览图及从 UIKit 读取已安装图标的行为。两条小屏界面测试覆盖中英文预览与未授权时的入口，均通过。首次打开依次预览图标、关闭、用样片练习，然后点「打开我的相册」才触发系统权限请求。
- 另外用 320 至 1728 像素的 12 种视口宽度检查离线图册和图标调研页的布局，验证图片放大、键盘前后切换、关闭后焦点回到原图、深色和减少动态效果。所有截图和样张都在本地，外部链接仅供主动查阅。

## 图标和资源核对

用 Xcode 的 `assetutil` 检查 0.56（25）的 App Store 签名包。默认文档 `AppIcon` 对应「灯塔」，另有四份备用文档。共 30 个 `Icon Image` 条目，每款 6 个。灯塔使用 1 个透明 PNG 前景，四款备选共有 24 个 SVG 图层，另有一份「月岸」的应用内简化标志。所有 7 张练习样片随包提供，测试逐一比对实际像素宽高与演示数据。

此次 iPhone 发布包的 `Assets.car` 为 49,577,864 字节。安装包为 55,944,517 字节。两项为导出时的本地文件大小，实际下载与安装体积以不同设备的 App Store 分发结果为准。

## 另测两项需要预授权的行为

从上述 23 个跳过项中，另取两个适合在封闭环境下验证的用例。新建一台空白 iPhone 18 Pro 模拟器，导入打包的日出样片，给测试 App 授予模拟器相册访问权。仅在这次测试副本中开启 `PIXORT_DISPOSABLE_SIM`，没有改变工程默认设置。两个用例均通过，未跳过、未重试，测试后已移除该临时模拟器。

- **相册写入和撤销**　测试在 PhotoKit 里创建两张样片，第一张加入新建的「Travel QA」相册。再添加两张时，只写入第二张。重复添加不新增成员。撤销最后一次有效归档后，相册里只剩第一张，两张原图都还在系统图库中。
- **后台分析受系统中断**　预授权后模拟蜂窝连接和任务过期。测试分析器未获得下载许可，没有触发蜂窝授权提示。任务中断后不计为用户主动暂停，重新读取状态也没有误记为分析完成。这一步没有实测运营商网络。Xcode 记录了一次高优先级线程等待较低优先级线程的运行时警告，没有给出源文件与行号。尚未确认对实体设备速度的影响。

## 离线图册与源文件

[并排比较](index.html)和五篇阅读页可在项目内打开。若要带到另一台电脑，可以只复制 `build/Studio/Delivery/Pixort-Preview.html`。单文件版内嵌图标、截图、评论编号表、分层源文件等本地资源，需要浏览器启用 JavaScript。点击外部来源才会联网。图标调研与相册工具调研各自注明取样范围。

重新打包需要 Python 3.9 或更高版本、`beautifulsoup4` 和 `Markdown`。只更新文字、图册或阅读页可直接运行 `python3 docs/pixort-2026-12/export_preview.py`。如需重新生成四款新图标的压缩包，在项目根目录运行以下两条命令。

```sh
swift scripts/generate_app_icon.swift --choices --all
python3 docs/pixort-2026-12/export_preview.py --icons
```

生成的 `build/Studio/Delivery/Pixort-Icons.zip` 包含 4 个 Icon Composer 文档、19 份 SVG 图层、灯塔的透明 PNG 前景、24 张 1024 × 1024 的 PNG 样张和 3 张对照图。`Pixort-Beacon.zip` 单独收录「灯塔」源文件、六张样张、主屏与选择器截图。打包时核对图层名称和 PNG 尺寸，再按字节比对源文件与压缩包。三张对照图和图册里的截图留作本次评审记录，后续更换设计时需另外更新。

## 复查方式与边界

以下命令在项目根目录、已安装 Xcode 命令行工具的 Mac 上运行。界面测试使用隔离的测试快照，部分场景会重设模拟器照片权限。复制命令时请用专门的测试模拟器标识。

```sh
swift test
bash scripts/check_layers.sh
python3 docs/pixort-2026-12/audit.py
xcodebuild test -project PhotoOrganize.xcodeproj -scheme PhotoOrganize \
  -configuration Debug -parallel-testing-enabled NO \
  -destination "platform=iOS Simulator,id=$SIMULATOR_UDID"
xcodebuild build -project PhotoOrganize.xcodeproj -scheme PhotoOrganize \
  -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO
```

- 未读取个人图库，未执行系统删除。系统图片只来自专用模拟器，演示场景用本次制作的样片。界面审稿由此前未参与制作的 AI 子智能体进行。
- 本轮不覆盖实体设备的 iCloud 原件、蜂窝网络切换、真实大图库吞吐量或长期耗电，也没有以脚本替代真人可用性测试。地名解析器已有的 `CLGeocoder` 弃用警告仍在。构建还提示未链接 AppIntents，跳过该框架的元数据提取。没有更改地理数据供应商。
