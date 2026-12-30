# 图甄图标和练习素材

## 2026-12-31 · 水滴玻璃里的灯塔相册

[浅色预览](../../PhotoOrganize/Resources/Assets.xcassets/AppIconPreview.imageset/Default.png) · [深色预览](../../PhotoOrganize/Resources/Assets.xcassets/AppIconPreview.imageset/Dark.png) · [Icon Composer 文档](../../PhotoOrganize/Resources/AppIcon.icon/)

默认「灯塔」沿用原来的标识和名称。四个备用图标保持原样。下方 12 月 27 日的截图记录旧版蓝布相册。

| 设计选择 | 考虑过的方案与取舍 |
| --- | --- |
| 封面沿用红白灯塔，改用粗线手绘，保留书脊、纸页和红书签 | 沿用旧版写实布纹和金属护角能表现装帧细节。手绘版省去这些纹理，让相册在小尺寸下仍有清楚的轮廓，也更贴近参考图。 |
| 缩小相册，给冰蓝与薄荷绿的玻璃边缘留出空间 | 旧版大相册能展示更多封面细节。新版相册约占画布宽度的七成，左上高光与右下亮斑都能完整露出。 |
| 将反光与插画分层，把绿色反光限制在边缘 | 仅靠系统外缘高光更易维护，但难以还原水滴的弧形反射。初稿的绿色反光覆盖了灯塔，收窄后保住了红白对比。额外的反光层是静态的，需要单独维护。 |

[Beacon.png](../../PhotoOrganize/Resources/AppIcon.icon/Assets/Beacon.png) 是内置 imagegen 生成的透明前景，尺寸为 1254 × 1254。[Waterdrop.png](../../PhotoOrganize/Resources/AppIcon.icon/Assets/Waterdrop.png) 是独立绘制的 1024 × 1024 透明光效层。浅深底色与前景缩放由 Icon Composer 控制。

<details>
<summary>相册前景生成提示词</summary>

Use case: logo-brand. Create one isolated foreground illustration for an iOS app icon, on genuine transparent background. Square canvas. Only one closed physical photo album. NO surrounding tile, no background or glass shell (will be added as a separate layer). Style: adorable, strikingly simple Japanese hand-inked 2D cartoon with lively slightly imperfect dark navy thick outlines, beautifully clear flat colors, minimal details. A flat sticker-like drawing without any sticker border. The small, chunky, almost square album is viewed nearly face-on from just slightly above so its cream page block is clearly visible along the bottom. Its top edge tilts 9 degrees counterclockwise (right corner raised), rounded ultramarine blue book spine on LEFT, a warm ivory white cover, a little vermilion-red ribbon bookmark peeking down from the pages. A single large square photograph mounted on the front fills most of the album cover with just a slim white margin, showing an extremely simple iconic red and white striped lighthouse on a tiny dark navy rock beside a deep blue sea wave under a bright sky-blue sky and a single butter-yellow sun. Bold readable few shapes, just one illustration, no tiny strokes, no textures, no words or letters. Give the cute nautical photo a playful hand-drawn style. The entire book has a solid outline. The design must read at 48 pixels. Let the complete album fill the square image with a tiny clear margin around all four sides. No cut off. No ground shadow. No extra objects. No text or watermark.

</details>

## 2026-12-27 · 四款可编辑的新图标

[图标调研](ICON-RESEARCH.md) · [并排比较](images/choices.jpg) · [主屏与小尺寸](images/on-screen.jpg) · [外观打样](images/six-appearances.jpg) · [切换演示](media/icon-picker.jpg)

旧版「灯塔」由内置图像生成工具根据选定的蓝布相册方案制作，单独输出透明背景的 1254 × 1254 前景插画。前景放在 Icon Composer 的独立图层，浅、深背景分别采用纯色 `#7A95BB` 和 `#374E71`。布纹、纸边、护角和灯塔是同一张插画的细节。系统生成投影、外缘与各类主屏外观。其余四个备选图标采用单独绘制的 SVG 图层。

| 文档 | 层次与识别细节 | iPhone SE 主屏，底栏中间 |
| --- | --- | --- |
| [灯塔 · AppIcon.icon](../../PhotoOrganize/Resources/AppIcon.icon/) | 手绘海岸嵌在浅色相框里，蓝布书脊和浅色纸页围住封面。 | [查看截图](media/icon-Beacon.jpg) |
| [心迹 · PixortRibbon.icon](../../PhotoOrganize/Resources/PixortRibbon.icon/) | 右侧卷边穿过前景，四处镂空随胶片的弧度转向。 | [查看截图](media/icon-Ribbon.jpg) |
| [银盐 · PixortLens.icon](../../PhotoOrganize/Resources/PixortLens.icon/) | 同心环表现银色镜筒，光斑和弧形反光在独立的镜片层内。 | [查看截图](media/icon-Lens.jpg) |
| [眨眨 · PixortMuse.icon](../../PhotoOrganize/Resources/PixortMuse.icon/) | 猫耳、脸颊和下颌分层。手绘眨眼与镜头共用一条视线。 | [查看截图](media/icon-Muse.jpg) |

默认文档为 `AppIcon`，对应「灯塔」。编译设置 `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES` 列出 `PixortRibbon`、`PixortLens`、`PixortMuse` 与 `PixortShore`。应用通过 [UIKit 的备用图标接口](https://developer.apple.com/documentation/xcode/configuring-your-app-to-use-alternate-app-icons)读取已生效的名称，选回默认的「灯塔」时传入 `nil`。图甄不会另外保存偏好。系统选择和应用中的预览页彼此独立。

在项目根目录执行以下命令。第一条生成五个图标各六种 1024 × 1024 PNG 样张。第二条只更新选择器使用的十张浅色和深色预览，按 252 点的三倍分辨率输出，采用 8 位 sRGB。应用的主屏图标来自原生 .icon 文档。

```sh
swift scripts/generate_app_icon.swift --choices --all
swift scripts/generate_app_icon.swift --previews
```

使用 `--choices` 时，「灯塔」的 PNG 文件名以 `PixortBeacon-` 开头。原生 `.icon` 文档保留 `AppIcon` 名称。

图册的四组图标样张采用 576 像素的 sRGB 缩略图。「灯塔」着色示例采用 0.645 色相，其余款式为 0.57，强度均为 0.34，实际着色与透明外观随主屏设置和壁纸变化。

## 原款「月岸」

在 Icon Composer 中打开 [PixortShore.icon](../../PhotoOrganize/Resources/PixortShore.icon/) 目录包。先以内置 `image_gen` 探索材质与轮廓，最终成品由五份独立绘制的 SVG 和原生材质组成。浅色从雾青过渡到瓷白，深色使用石墨与青灰。两张相纸略微错开，远近两道岸线只在交会处显出细薄的折光。月亮留在画面左上、靠近两层交叠处，避免缩小后贴住边框。没有把探索阶段的位图嵌入图标。主屏幕的圆角和透明、着色等外观交给系统。

| 图层 | 文件 |
| --- | --- |
| 前页 | [Mist.svg](../../PhotoOrganize/Resources/PixortShore.icon/Assets/Mist.svg) |
| 背页 | [Slide.svg](../../PhotoOrganize/Resources/PixortShore.icon/Assets/Slide.svg) |
| 月亮 | [Moon.svg](../../PhotoOrganize/Resources/PixortShore.icon/Assets/Moon.svg) |
| 远岸 | [Far.svg](../../PhotoOrganize/Resources/PixortShore.icon/Assets/Far.svg) |
| 近岸 | [Near.svg](../../PhotoOrganize/Resources/PixortShore.icon/Assets/Near.svg) |

选中「月岸」时，首页和欢迎页的标志使用另行制作的 [PrintMark.svg](../../PhotoOrganize/Resources/Assets.xcassets/PrintMark.imageset/PrintMark.svg)。小尺寸减少材质层次，保留相纸、山水和月亮。

### 查看与复现

[图标配对](images/icon-pair.jpg) · [主屏实测](media/springboard.jpg) · [小尺寸检查](images/icon-sizes.jpg)

iPhone SE 模拟器主屏上，第二排最右侧是图甄。可逐张核对[原色](media/se-light.jpg)、[深色](media/se-dark.jpg)、[透明](media/se-clear.jpg)和[着色](media/se-tint.jpg)外观。这里展示的是系统实际渲染，壁纸与其他图标都保留在画面里。

需要重现「月岸」时，运行上文的 `--choices --all` 并取 `PixortShore-` 开头的六张预览。以下简写命令只导出当前默认款「灯塔」。第一条单张输出到 `build/Pixort-AppIcon.png`，第二条在 `build/Pixort-Icon-Exports` 中生成六张 1024 × 1024 预览。

```sh
swift scripts/generate_app_icon.swift
swift scripts/generate_app_icon.swift --all
```

导出图带系统圆角与材质，只用于预览。应用继续使用分层文档。图册中「月岸」的六张缩略图按 iOS 27 外观以 430 × 430 导出。早期「月岸」着色样张使用色相参数 0.56、强度 0.2，实际主屏按用户偏好着色。透明样张的观感也会随背景变化。主屏实测前移除了测试程序的图标。

`PrintMark.svg` 保留 832 × 832 的矢量坐标，固有尺寸为 192 × 192。这样能减少资源目录生成的备用位图体积，同时保留矢量表示。它和主屏图标使用不同的资源。

<details><summary>材质草图提示词（内置 image_gen）</summary>

```text
Use case: logo-brand
Asset type: isolated foreground symbol for a high-end native photo curation application icon, 1:1 transparent.
A very simple, exceptionally restrained, beautifully tactile sculpted symbol, straight on: Two precisely cut overlapping photographic slides made of frosted opal glass, softly and just slightly fanned. Back slide angled 12 degrees counterclockwise, front slide nearly upright angled 4 degrees clockwise. A broad elegant squarish silhouette. Front slide is itself the landscape, not a thick polaroid frame. Its one unmistakable motif is a serene flowing folded ribbon like two softly curving hills in quiet relief, sweeping down from the left and up gracefully to the high right like a very subtle check. One small luminous pearl white sun disk on the left in the sky. Nothing else. The lower fold is smoke blue-grey frosted translucent etched glass against softly diffused white. The thin exposed back slide is also frosted opal. Smoothly rounded corners. Tiniest polished hairline chamfer glints, delicate contact shadows, creamy diffusion, luminous light falloff, precision-cut contours. White porcelain, moonstone and misty silver-blue monochrome only. Extremely restrained close range of values with enough dimension to see the emblem at a small size. Quiet Japanese industrial design, jewel-like finish with almost no decoration. Very clean, never gaudy or colorful. No colored blocks or flat shapes of color, no dark outline, no black, no harsh contrasts, no thick white border, no colored sun. No photographic landscape, no trees or realistic elements, no waves of water. No words, numbers, checkmark glyph, glitters, shadows outside the silhouette, additional badges or extraneous detail. Exactly one floating symbol centered against a fully TRANSPARENT background, no extra app tile behind it or view of a phone, no cropping.
```

</details>

## 练习用图

用内置 `image_gen` 生成四幅原创画面，再以其中两幅为参考生成三张不同瞬间。生成结果经系统工具转为 JPEG，随 App 本地提供。样片中的拍摄参数、分组、位置、时间、实况与云端状态均为演示数据。样片练习和自动化演示不读取个人照片。下列分辨率为实际图片尺寸，练习用的合成器材参数独立存储。两幅列表式手机截图由 [DemoArtwork.swift](../../PhotoOrganize/Views/Photo/DemoArtwork.swift) 随语言绘制。

### 湖上帆船

[artwork-sunrise.jpg](../../PhotoOrganize/Resources/Assets.xcassets/artwork-sunrise.imageset/artwork-sunrise.jpg) · 1122 × 1402

<details><summary>生成提示词</summary>

```text
Use case: photorealistic-natural
Asset type: original portrait-oriented photographic print for the introductory photo in a premium iPhone photo editing app. Generate only a borderless photograph, full bleed 4:5 vertical, no UI.
Primary request: A stunning analog travel photograph taken from a neighboring boat at sunset on a tranquil lake framed by hazy layers of forested Chinese hills. A single traditional sailing skiff with one huge vivid translucent burnt tangerine triangular sail looks like a glowing folded paper sculpture with a real wooden mast and fine authentic rigging. The near-black wooden hull occupies about 44% of the image width, placed in the lower middle a little to the right, one very small boatman in warm white linen for scale on its left. A luminous glimmer of sun behind thin mist in the upper left third above receding mountains, muted butter gold atmosphere. Water fills the lower half, with rich petroleum teal rippled reflections, a striking vertical break of shimmering golden light along the left of the skiff, organic fragments of a reflected scarlet sail and a slight wake. Deeply atmospheric yet the boat and the sail are beautifully sharp. Spare, sophisticated, composed. Handheld 85mm fine art travel photography, richly printed 35mm color negative, cinematic natural light and fine grain with imperfect detail, striking warm orange and cool blue-green, full tonal range. Looks like a once-in-a-lifetime authentic memory from a talented photographer, not an illustration.
Constraints: one boat only with one distinct sail, no text or logos, no typography, no frame, no graphic design, no modern buildings, no religious symbols, no large foreground distractions, no overprocessed HDR.
```

</details>

### 树影下的街道

[artwork-city.jpg](../../PhotoOrganize/Resources/Assets.xcassets/artwork-city.imageset/artwork-city.jpg) · 1448 × 1086

<details><summary>生成提示词</summary>

```text
Use case: photorealistic-natural
Asset type: an original standalone horizontal 4:3 travel photo, no borders/text/graphics.
Primary request: A candid summer street photograph in an old Chinese waterside town in Zhejiang. A young adult woman seen from behind with loose dark hair wearing an elegant lemon yellow flowing linen dress and flat sandals walks briskly to the left, past an aged pale cream stucco wall with deep green doors and a simple bamboo bicycle leaning against it. Cropping catches her in a joyful moment with the dress lifting in a light breeze. A single warm vermilion lantern under the patina of black roof tiles on the right. Strong diagonal shadows on the upper half of the wall from a plane tree. A slice of old flagstone paving foreground. 35mm lens, casual, sunlit, vivid and unposed, slight motion in the fabric. Composition like a wonderfully observed analog photo, limpid summer colors and tactile film grain, warm sun, cool teal in shadows. Breathe deeply. No text, no writing or numbers anywhere, no montage. Only one person. Full bleed.
```

</details>

### 连拍，走过墙边

[artwork-walk.jpg](../../PhotoOrganize/Resources/Assets.xcassets/artwork-walk.imageset/artwork-walk.jpg) · 1448 × 1086 · 参考图为前文的 artwork-city.jpg

<details><summary>生成提示词</summary>

```text
Use case: precise-object-edit. Generate another photo in this 4:3 photo burst, from the very same camera at the same moment. Keep the wall, light, shadows, bicycle, water, lamp, buildings, color, woman's appearance, hair, yellow dress and shoes and the camera still. Only change the pose and position of the woman, as if the photo was taken about 1 second earlier in the same sequence while she's walking toward the left. She should be 2 meters further to the RIGHT of her current position, centered in front of the cream wall between the bike and the left door, her right hand raised to hold back her dark hair. A more natural relaxed posture with the full flowing dress gathered into the breeze, slight motion blur at her feet. Exactly ONE person. No text or graphics.
```

</details>

### 连拍，门前停留

[artwork-door.jpg](../../PhotoOrganize/Resources/Assets.xcassets/artwork-door.imageset/artwork-door.jpg) · 1448 × 1086 · 参考图为前文的 artwork-city.jpg

<details><summary>生成提示词</summary>

```text
Use case: precise-object-edit. Create the previous picture in the same burst on the same phone. Same lovely analog 4:3 horizontal travel photo, same scene, same sunlight, same camera, and same woman in her bright yellow dress. Keep the walls, tree shadow, bike and lantern absolutely identical. The woman is now standing in front of the leftmost green door at 28% image width, turned away from the viewer looking back to her right towards the wall, her dress flowing gently, arms relaxed at her sides, back to camera. One person only, no new objects, no text, very realistic.
```

</details>

### 山脊和林间小径

[artwork-mountain.jpg](../../PhotoOrganize/Resources/Assets.xcassets/artwork-mountain.imageset/artwork-mountain.jpg) · 1122 × 1402

<details><summary>生成提示词</summary>

```text
Use case: photorealistic-natural
Asset type: borderless portrait 4:5 photograph from an outdoor adventure.
Primary request: a wild, cinematic and breathtaking photograph of a distant steep jagged snow-capped mountain bathed in coral apricot last light of day in the top half, silhouetted deep teal spruce foothills below, a tiny lone trekker wearing an orange tent-like jacket on the shadowed moody foreground, near the lower center, standing on a path amid amber wildflowers and tall grasses. Elegant strong diagonal, blue shadow snow contrasting the peachy last light, pale powder blue sky and a few streaks of cloud. Fine-art analog 35mm trekking photo, real mountain textures and small details, natural film grain. One beautiful simple, harmonious, believable moment. No text or graphics. Full bleed.
```

</details>

### 连拍，徒步者

[artwork-hiker.jpg](../../PhotoOrganize/Resources/Assets.xcassets/artwork-hiker.imageset/artwork-hiker.jpg) · 1122 × 1402 · 参考图为前文的 artwork-mountain.jpg

<details><summary>生成提示词</summary>

```text
Use case: precise-object-edit. A slightly different handheld photo in a sequence, same portrait 4:5 film look, same focal length, mountain views and same landscape, evening light and composition except that we have stepped to the side so the trekker is 1/3 from left and walking to the right, silhouetted in profile. Keep the same tiny size, orange jacket with hood and the same backpack. One trekker only. Keep the mountain summit and sunset above. No text or graphics.
```

</details>

### 窗边的咖啡

[artwork-coffee.jpg](../../PhotoOrganize/Resources/Assets.xcassets/artwork-coffee.imageset/artwork-coffee.jpg) · 1122 × 1402

<details><summary>生成提示词</summary>

```text
Use case: photorealistic-natural
Asset type: genuine-looking film photograph for a gallery, portrait 4:5 full bleed.
Primary request: cinematic unstyled late-morning still life of an ivory ceramic flat white with a white rosetta on the surface, on an ivory saucer, and an exceptionally golden imperfect flaky croissant on a small white side plate. A folded ultramarine blue and white striped cloth napkin to the side. Small sunlit cafe table of walnut wood, near a window, soft plant shadows moving across the table, dramatic diagonal midday sun against teal shadows. Candid overhead shot from 65 degrees down, slightly off center, a scattering of crumbs. Warm and intimate everyday photography, printed analog film colors, very tactile and detailed. Only one cup, no people, no labels, no text, no graphics.
```

</details>
