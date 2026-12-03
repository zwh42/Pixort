# 图甄 / Pixort 设计优化 · 2026-11-14

本轮在用户此前批准的 A「清透原生」基础上完成原生首页与范围页优化。本地代码已更新；未上传或发布商店版本。技能调研覆盖 14 个候选，三项新技能已安装到本机，详见 [来源、热度与安装版本](../research/2026-11-14-ios-design-skills/README.md)。

## 改动

- 首页：保留照片优先的白色 / 墨绿画布；照片预览采用轻微高度节奏，保持原片、不加遮罩或滤镜。首次进入时以一个填色入口突出滑动整理；已有任务时，填色主入口切换为继续整理，包含真实决定数和进度。待复核提到历史之前，历史和保护收为一组轻量入口。
- 范围页：三个预设改为带 SF Symbols、选中描边和勾选的卡片；选中后显示对应说明。自定义模式不显示只适用于快捷预设的跳过说明，避免误导。原有月份、随机分组和范围筛选行为保留。
- 动态字号：辅助字号下预设卡片改为纵向列表，图标和勾选位于标题上方以保证文字整行宽度；照片类型与数量改为上下排列、开始按钮展开为整行，长范围说明移至可滚动区域，底部仅保留照片数与开始按钮。首页隐藏纯装饰预览、重复介绍与装饰箭头，标题仍按系统字号缩放，图库来源与数量可自动换行；范围页收起重复页头，保留导航标题，支持纵向滚动。
- 操作反馈：自定义卡片使用一致的 120 ms 透明度反馈，不移动点击区域；Reduce Motion 下关闭该动画。预设保留原生 Button 的 selected trait，装饰图标不参与朗读。
- 中英双语：新增四条界面文案均进入两套本地化目录，保留任务和筛选的可访问标识符。

## 可查看的结果

[打开前后对比与原生截图](design-skills-preview.html)。截图来自专用模拟器演示数据，不包含用户照片。首页预览仍只从有限候选中读取本地缩略图，不额外扫描整库，不联网下载装饰照片。

## 验证

- **领域测试**：`build/design-skills-domain-tests-unsandboxed.log`，95 项通过。初次沙箱运行时 HEIC / Vision 系统服务不可用；正常本机权限运行同一份代码全部通过。
- **iOS 26.5 / iPhone 17 Pro**：7 项本地化检查通过；界面验证覆盖中英内容分类、英文最大字号复核、浅深色主流程、四种语言 / 外观组合下启用与禁用按钮的 OCR 检查、月份历史与重启恢复，共 6 种 UI 场景。初轮 `DesignSkillsUI.xcresult` 的恢复用例暴露滚动定位问题，已修复并在后续结果包复测；未将这个初轮失败结果包标为全通过。
- **iOS 18.5 / iPhone SE（375pt）**：`DesignSkillsSmallIOS18.xcresult` 的浅深色主流程通过；`DesignSkillsSmallIOS18Final.xcresult` 的英文最大字号整理 / 复核和恢复流程两项通过；最终 `DesignSkillsSmallIOS18Verified.xcresult` 的四组按钮 OCR 检查和最新预设排版 / 最大字号恢复两项通过。补测的内容分类也通过。
- **最终 iOS 26 大字号复测**：`build/DesignSkillsIOS26Verified.xcresult`，最新代码的随机预设、保留 / 稍后、跨模式继续任务、重启恢复共一条完整用例通过（46.7 秒），无失败。
- **静态检查**：三个修改视图的所有本地化字面量在中英目录均存在；对比页 10 个本地资源链接有效；三个已安装 SKILL.md 与记录的上游提交 SHA-256 一致。

本轮实测修复了小屏大字号下底部说明过高、预设图标挤压英文单词的问题。自动化助手同时修正了固定导航 / 底栏之间的双向滚动、避免从固定操作区开始手势，以及查询尚未实例化的 List 行时错误读取标识符的问题。

配色沿用原有语义 token，本轮使用的 12 组正文 / 背景组合均达到 4.5:1，最小为 5.16:1，见 [对比度计算](DESIGN_SKILLS_CONTRAST.json)。分隔线是装饰性分组；选中状态由高对比勾选和描边共同表达。

目标仍为 iPhone 竖屏、最低 iOS 18；没有扩展 iPad 或横屏产品支持。本轮不把模拟器结论延伸为完整 VoiceOver 人工走查或大图库真机性能认证。

## 涉及文件

- `PhotoOrganize/Views/HomeView.swift`
- `PhotoOrganize/Views/ScopeView.swift`
- `PhotoOrganize/Views/KachaUI.swift`
- `PhotoOrganize/Domain/Localization/{en,zh-Hans}.lproj/Localizable.strings`
- `PhotoOrganizeUITests/KachaFlowTests.swift`：改进固定栏之间的双向滚动定位，补充实际大字号截图

保留原始生产文件备份与逐文件差异于 `build/design-skills-backup/`、`build/design-skills-*.swift.diff`，便于本地核对。
