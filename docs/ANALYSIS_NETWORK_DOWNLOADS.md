# 分析中的 iCloud 下载与流量确认

日期：2026-11-10。

## 行为

- 每张照片先尝试本地原始资源和本地预览。仅当 PhotoKit 明确报告需要联网或预览仅在 iCloud 时，才进入下载策略；全在本地的图库不会出现流量提示。
- 普通 Wi-Fi、非计费有线连接：自动允许获取当前分析所需的原件或预览。通过 Apple PhotoKit 直接获取，不上传到开发者服务。
- 蜂窝数据、系统标为昂贵的连接（包括可能使用移动数据的热点）及其他未知计费属性的在线连接：显示「允许本次使用流量」／「仅分析本地照片」。同一次分析共用选择，后续手动分析重新询问，不持久保存移动数据同意。
- 离线或网络尚未确定：仅本地分析。拒绝流量后继续处理本地资源，不重复询问，不把未下载的原件认定为完全重复。
- 开启自动分析时，之前因缺少云端资源未完成校验的结果，可在 Wi-Fi 可用后自动补齐。已尝试联网但下载失败不会立即循环扫描；可手动重试。
- 检测到连接类型变化时取消当前分析请求，按新网络重新检查权限并重新扫描。用户暂停、关闭自动分析、切换来源或删除处理会取消等待中的确认，不留下悬挂任务。
- 首页、设置和范围页继续显示整体处理进度；获取云端资源时额外显示当前资源的下载百分比与进度条。

原始资源通过 [`PHAssetResourceRequestOptions.isNetworkAccessAllowed`](https://developer.apple.com/documentation/photos/phassetresourcerequestoptions/isnetworkaccessallowed) 控制联网，下载百分比来自 Apple 的 [`progressHandler`](https://developer.apple.com/documentation/photos/phassetresourcerequestoptions/progresshandler)。本地失败后仅对明确需要联网的资源重试，不把所有读取错误都当成 iCloud 缺少原件。

PhotoKit 的资源请求没有独立的「仅 Wi-Fi」参数。本实现通过网络监测、下载前检查和路径变化后取消请求实现策略；路径检测和系统取消存在响应时间，不能承诺网络切换瞬间零蜂窝字节，也不控制系统照片 App 自身的 iCloud 同步。

## 验证范围

初期使用不执行真实网络请求的受控分析器验证策略、提示等待与取消。界面测试在专用模拟器中运行，使用 Debug 双重标记启用的受控夹具及独立状态文件，不写正常使用的扫描结果；Release 不包含该夹具入口。

随后已安装 Release 0.42（7）到用户 iPhone 12，并完成真实 Wi-Fi iCloud 原件下载验证：同一资源由本地不可读变为可在禁止联网时完整读取，原件 3,070,507 字节；同时验证分析中可整理及本地原图优先。详见[真机验证记录](DEVICE_ICLOUD_VALIDATION_2026-11-10.md)。手机没有可用 SIM 卡或移动数据，真实蜂窝提示及传输未验证；系统存储回收、网络切换时的实际字节消耗、万张图库耗时仍未验收。未提交商店。应用内中英文隐私说明及本地发布站点隐私页面已同步更新，未发布线上站点。

## 验证结果

- SwiftPM 83 项通过、0 失败，见 `build/network-analysis-swift-tests.log`。
- iOS 单元测试 127 项通过、2 项需显式开启的集成测试跳过、0 失败；其中新增 12 项下载策略测试全部通过。见 `build/network-analysis-final.log` 和 `build/NetworkAnalysis-Final.xcresult` 的单元测试阶段。该命令后续 UI 阶段遇到旧范围页首屏断言失败后主动中断，不能将整个命令描述成通过。
- 策略用例覆盖 Wi-Fi 放行、流量确认前不放行、同意作用于本次分析、拒绝后不重复询问、离线结果重启后补齐、下载失败不循环重试、Wi-Fi 切流量取消请求、暂停和关闭自动分析取消提示等待、未知网络仅本地、其他在线连接询问、全本地无提示和新一轮重新取得同意。
- 3 项中英文 UI 用例最终通过：普通自动分析与重启复用、首页及设置页的流量确认、双语隐私政策。见 `build/NetworkAnalysis-UI-Verified.xcresult` 和 `build/network-analysis-ui-verified.log`。
- 完善提示文案后，双语流量确认和本地化测试再次通过，见 `build/NetworkAnalysis-PromptFinal.xcresult` 和 `build/network-analysis-prompt-final.log`。UI 证明拒绝后分析继续、设置页确认不收起设置页、同意后本次分析完成。
- Release 模拟器构建通过，见 `build/network-analysis-release-final.log`。另确认 Release 可执行文件不包含 `--analysis-cellular-ui-fixture`。
- 分阶段验证中曾出现设置页被全局提示框收起、提示组件未获得环境对象导致启动崩溃等失败，均已修复后重新验证；失败结果包保留，不宣称首次运行零失败。原普通分析 UI 用例也补充了范围页快捷预设出现后的滚动定位，保留原组数和完成状态断言。

截图：[中文首页确认](screenshots/cellular-consent-zh-hans-home.png)、[英文设置页确认](screenshots/cellular-consent-en-settings.png)。
