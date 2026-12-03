# 咔嚓：极简 App 研究与体验调整

日期：2026-09-24。本文接续 [第一轮 UI 调整](UI_REFRESH.md)。

本轮检索了任务、笔记、写作、相机、健康和照片整理产品，重点阅读官方产品页、设计文章和设计者访谈，并查看 Bear、Halide 的官方手机界面。下面是可核对的样本与设计判断，并非八款产品的完整上手评测。

## 参考样本

| 产品与来源 | 可借鉴之处 | 对咔嚓的取舍 |
| --- | --- | --- |
| [Things 3](https://culturedcode.com/things/features/) | 主任务清楚，日期、标签等细节按需展开；[支持整体界面随字号调整](https://culturedcode.com/things/blog/2023/09/things-big-and-small/) | 先选择整理内容，再设置范围；较少使用的照片类型折叠。保留辅助字号布局。 |
| [Bear](https://bear.app/) | 内容为主，编辑与导航控件克制，文字层次清楚 | 继续使用系统字体、轻分隔和中性色；首页用用户自己的照片建立视觉重点。 |
| [Halide Mark III](https://www.lux.camera/halide-mark-iii/) | 默认只呈现必要控件，照片占据主要区域；[手机操作放在底部](https://www.lux.camera/halide-pro-camera-for-ipad/) | 照片保持比例，操作固定底部，避免每次决定前滚动寻找按钮。 |
| [iA Writer](https://ia.net/writer) | 有意识地控制功能密度，[聚焦模式](https://ia.net/writer/support/editor/focus-mode?platform=iphone)帮助专注当前内容 | 每次整理以当前照片为中心，缩短常驻说明，细节仍可点开。 |
| [Clear](https://apps.apple.com/us/app/clear-to-dos-reminders/id493136154) | 直接手势与即时反馈是体验的一部分 | 左右滑时显示待删／保留意图，辅以轻触感；同时保留文字按钮。照片已经有丰富颜色，不引入彩虹背景。 |
| [Gentler Streak 设计者访谈](https://www.sketch.com/blog/gentler-streak/) | 亲近、自然的文案，让日常操作有节奏而少压力 | 用“从一小部分照片开始”和温和的完成页，支持犹豫时稍后再看。 |
| [CleanMyPhone](https://macpaw.com/cleanmyphone) | 相册整理场景中的视觉分组与明确操作；[官方产品说明](https://macpaw.com/support/cleanmyphone/knowledgebase/about) | 保留相似组比较、数量和最终复核；这轮不新增存储焦虑提示或大面积统计面板。 |
| [Notion](https://www.notion.com/en-gb/help/customize-and-style-your-content) | 清楚的文字层级与简单页面样式；[页面定制](https://www.notion.com/en-gb/help/guides/getting-started-with-page-customization)让内容有自己的重点 | 延续属性行、暖白与深灰。照片页保持看图和做决定的节奏。 |

共同的启发是把注意力留给当前内容，把次要选择放在需要时，并让高频动作的位置、反馈、恢复方式保持一致。视觉风格容易复制；这些细节能否降低整理负担，仍需实际用户使用验证。

## 已落地的调整

1. **首页有自己的照片。** 标题改为“留下喜欢的。”，无进行中任务时展示最多三张本机预览；有任务时优先显示继续整理。预览只检查前 120 项元数据、最多请求三张本机缩略图，不为首页额外扫描图库或下载云端照片。演示图库对相同图片资源去重。
2. **先决定整理什么。** 范围页先给出全部、重复、相似，截图等类型放入“其他照片类型”。选中类型、数量和开始按钮保持明确；时间、地点和设备来源仍可组合使用。
3. **高频操作固定在底部。** 普通字号的保留、待删、稍后、保护始终位于照片下方；撤销与复核固定在最底部。照片按原比例适应剩余空间。辅助字号时转为可滚动纵向操作，避免大字挤压照片和按钮。
4. **每次选择有清楚反馈。** 横向拖动显示保留／待删标签，提供系统轻触感；启用减少动态效果时取消旋转。单张照片作为一个可访问元素，详情仍可轻点打开。手势不替代明确按钮。
5. **结束有可理解的结果。** 本轮看完后展示实际决定、待复核与稍后数量；有待复核项目才给出复核主按钮，有稍后项目可以继续查看。删除前仍要复核，所有保护与撤销规则保留。
6. **主流程保持一致。** 中英文本同步，深浅色按钮继续使用明确前景和背景色。网页演示同步首页和范围页结构；原生版的固定照片操作区和触感由 SwiftUI 实现。

没有改动照片识别、离线地名库、搜索、筛选、保护或最终删除的数据规则。右上状态描述的是本机／离线整理模式，不把它当作每次写盘成功的承诺；原有保存失败提示保留。

## 截图

全部截图使用演示图库。

| 首页浅色 | 首页深色 |
| --- | --- |
| ![浅色首页](screenshots/experience/light-home.png) | ![深色首页](screenshots/experience/dark-home.png) |

| 范围选择 | 照片操作 |
| --- | --- |
| ![范围选择](screenshots/experience/light-scope.png) | ![深色照片操作](screenshots/experience/dark-workspace.png) |

[本轮完成页](screenshots/experience/completion.png) · [继续上次整理](screenshots/experience/light-resume.png) · [地点搜索](screenshots/experience/dark-places.png)

## 验证记录

- iPhone 17 Pro / iOS 26.5：深浅色首页、范围、地点、工作区及继续任务流程通过，英文最大辅助字号可进入整理和复核；已逐张检查截图。
- iPhone 16e / iOS 18.5（390 × 844 pt）：固定操作区、撤销恢复进度、结束状态与英文最大辅助字号通过。四个操作按钮无需滚动即可触及，高度均至少 44 pt，照片区域大于 160 pt。[小屏操作区](screenshots/experience/small-pinned-actions.png) · [小屏完成页](screenshots/experience/small-completion.png)。
- 底部开始按钮继续使用截图 OCR 验证：深浅色 × 中英文 × 可用／禁用，共 8 种状态均读到文字。
- 网页 114 项逻辑检查和 8 项外观检查通过；实际浏览器检查 320 / 390 px 下的范围选择与折叠类型，未出现横向溢出或脚本错误。
- 第一轮发现并修复折叠容器覆盖子选项无障碍标识、预览去重的惰性遍历重复求值问题；照片区域统一为一个无障碍元素后，小屏点击、布局及撤销用例复跑通过。
- 原生汇总：72 项非交互用例与 9 项 UI 用例通过；2 项需要显式开启的服务／真机集成用例跳过。覆盖离线省市和模糊地名搜索、来源筛选与批量标签、保护记录、外观切换后的进度恢复。来源入口移动后，旧测试误判底栏后方的列表行可点击；补上完整可见区域检查后，筛选与标签保存定向复测通过。
- 结果包见 `build/Experience-Visual-Final-20260924.xcresult`、`build/Experience-Small-Screen-20260924.xcresult`、`build/Experience-Regression-20260924.xcresult`、`build/Experience-Source-Verified-20260924.xcresult`。汇总综合了修复后的定向复测，不表示最初运行零失败。
- iPhone Release 0.3.0（2）构建成功，系统 `codesign --verify --deep --strict` 验证通过；日志为 `build/Experience-release.json` 和 `build/Experience-release.log`。
- 真机后续于 9 月 25 日完成：iPhone 12 / iOS 26.6，83 项通过、3 项可选集成测试跳过；新版 Release 已安装并启动，原进度及偏好已逐字节恢复。触感主观体验仍需实际使用判断。完整过程见 [真机验证记录](DEVICE_EXPERIENCE_VALIDATION.md)。

## 后续体验判断

这一轮不宣称已建立竞争壁垒或提升留存。值得观察的是首次进入整理所需操作、连续处理一组照片时是否需要寻找按钮、用户是否理解保护与待删的区别、返回 App 后能否自然接上进度。先用当前版本实际整理，再据观察决定是否需要更强的分组呈现或个人化回顾。
