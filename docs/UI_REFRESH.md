# Kacha UI 优化 · 2026-09-24

## 参考与取舍

参考用户提供的[小红书极简 App 笔记](https://www.xiaohongshu.com/explore/67f5093b000000000f03869d)，已查看正文与三张配图；结合 [Notion 的页面样式](https://www.notion.com/help/customize-and-style-your-content)和[移动端页面导航](https://www.notion.com/help/workspaces-on-mobile)，采用黑白灰、清楚的文字层级、轻分隔和属性行。保留 iOS 原生导航、设置与照片操作，未复制参考图中的新闻内容或订阅界面。

## 已实现

- 首页压缩说明和模式入口的高度；继续上次整理优先展示，并显示真实进度。保护照片入口保留明确计数。
- 选择范围将时间、地点、设备与来源排为属性行；照片类型增加轻量图标、数量和选中状态；底栏固定展示范围计数和开始按钮。
- 地点搜索增加搜索框表面，突出常用地点与照片数量；较长的离线库说明改为可展开内容，联网补充与坐标发送说明仍保留。
- 照片页突出保留操作，待删使用红色文字的次要按钮；最终删除保持红色确认按钮。
- 共用语义配色与 8 pt 圆角按钮。浅色主操作深底浅字，深色主操作浅底深字，禁用状态也保留可读文字。
- 辅助字号时属性行和底部操作纵向排列；按钮最小高度 48 pt，并尊重减少动态效果设置。
- 网页演示同步配色、行间距、继续整理顺序和主要操作。实际照片颜色不变。

本轮仅调整展示层，没有改变地点识别、筛选、整理、保护和复核删除规则。

## 验证

- 网页逻辑检查 114 项、外观检查 8 项通过；主要、次要、危险文字与对应中性表面的对比度至少 4.5:1。
- 实际浏览器 390 pt 窄屏确认深色首页及范围入口，未出现横向溢出；开始按钮深字浅底。
- 原生共 85 项：72 项非交互用例通过，2 项需要真机授权的集成用例跳过；10 项常规 UI 用例验证通过，1 项真实图库 opt-in 用例跳过。第一轮地点覆盖统计因列表懒加载和 Label 标识传播未被旧查询找到；修复文字标识、装饰图标辅助功能及测试滚动后，单项重跑通过。
- 最终深浅色全流程截图检查通过；开始整理按钮继续采用截图 OCR，覆盖中英 × 深浅 × 可用/禁用 8 种状态。截图等待画面稳定，避免截到弹层动画中间帧。
- 英文最大辅助字号、来源筛选、保护记录恢复和复核操作均纳入回归。
- iOS Release 已签名构建成功（0.3.0 / build 2）。本轮尚未更新真机：iPhone 12 处于锁定状态，CoreDevice 返回 10003 / 1016；未改动手机中的数据和设置，解锁后可继续安装。

结果包：`build/UIRefresh-20260924.xcresult`（第一轮）、`build/UIRefresh-PlaceVerified-20260924.xcresult`（地点修复）、`build/UIRefresh-VisualFinal-20260924.xcresult`（最终视觉与按钮 OCR）、`build/UIRefresh-ListsVerified-20260924.xcresult`（其余列表底色统一后的大字号、来源和保护复核，3/3 通过）。整体与定向复跑汇总计数，不代表第一轮零失败。签名构建日志：`build/UIRefresh-release-ready.json`。

## 截图

- [浅色首页与继续整理](screenshots/ui-refresh/ui-refresh-light-resume.png)
- [深色选择范围](screenshots/ui-refresh/ui-refresh-dark-scope.png)
- [深色地点搜索](screenshots/ui-refresh/ui-refresh-dark-places.png)
- [深色照片整理](screenshots/ui-refresh/ui-refresh-dark-workspace.png)

全部为演示图库截图。
