"use strict";

// All images are local. These are screenshots of the native app.
const chapters = [
  ["练习", [
    ["welcome", "先看样片", "初次打开可以先练习。点「打开我的相册」时，才请求照片权限。"],
    ["practice", "左滑标记", "可以向左滑，也可以点下方按钮。标记待删后，照片仍留在相册中。"],
    ["undo", "试一次撤销", "练习用三张内置样片演示归档、待删和撤销，不会写入个人整理记录。"]
  ]],
  ["挑片", [
    ["home", "完整画幅", "日期和地点紧跟照片。盾牌负责图甄内的保护，心形保留给系统收藏。"],
    ["day", "回看同一天", "看不出一张照片好在哪里时，翻翻它前后的画面。查看不会推进本轮进度。"],
    ["full", "看清四角", "照片详情可以进入全屏。放大看细节，再缩回原比例。"]
  ]],
  ["对比", [
    ["strip", "相邻照片", "横幅下方的余量用来展示同组照片。描边标明当前这一张。"],
    ["linked", "联动放大", "双击或捏合其中一张，对照另一张的相同位置。"],
    ["unobstructed", "暂时收起标注", "把参数、角标和放大按钮一起收起，露出照片边角。"]
  ]],
  ["筛选", [
    ["scope", "选这一轮的范围", "用真实缩略图和数量选照片类型。点「开始整理」前都可以返回。"],
    ["filters", "组合条件", "用地点、设备、方向和镜头缩小范围，先看符合条件的张数。"],
    ["dates", "选一段时间", "从最近七天到去年，六个快捷范围都允许再微调。"]
  ]],
  ["复核", [
    ["review", "全选也能对照", "整组都选中时，每张照片下仍能进入比较。收藏项目单独提醒。"],
    ["warning", "先说清后果", "确认前再次列出选中的收藏和整组风险。这里展示的是演示图库。"],
    ["excluded", "单独排除收藏", "一次取消勾选收藏，其余两张的勾选保持不变。"]
  ]],
  ["归档", [
    ["album", "加入相册", "已经加入的相册会显示勾。搜索、置顶和新建入口分开。"],
    ["tray", "连续归档", "将常用相册留在照片下方。可自行选择归档后是否保留并前进。"],
    ["picks", "补入推荐", "手动选中的照片始终保留，添加推荐只会补充新的选择。"]
  ]],
  ["回顾", [
    ["summary", "晚点再继续", "把这次留下的几张照片放在一起，中途结束也能接着看。"],
    ["progress", "月份进度", "每个月都有自己的封面和进度。数字旁边可以展开计算说明。"],
    ["month", "回到一个月", "从剩余的照片继续，或者找到先前保留的一张，重新整理。"]
  ]],
  ["小屏", [
    ["oldest", "从旧到新", "在 iPhone SE 的窄屏上也能看到进度、拍摄日期和手势的替代按钮。"],
    ["xl", "超大文字", "英文界面在辅助功能最大字号下保留文字操作，同时给照片留出空间。"],
    ["xl-review", "大字复核", "网格切成单列。照片可以滚动查看，已选数量和提交操作留在底部。"]
  ]]
];

const edits = [
  ["首页的主次", "原版", "before-home", "home", "把频率较低的操作收到名称菜单里。底部三个动作写清楚，复核入口随待删数量变化。"],
  ["筛选的次序", "原版", "before-scope", "scope", "先看不同类型有哪些照片，再叠加地点和设备条件。开始按钮旁直接显示这轮能看到多少张。"],
  ["被挡住的比较", "首稿", "draft-review", "review", "首稿在整组选中时只留下警告。现在风险提示和比较可以同时看到，不必先取消勾选。"],
  ["相册栏的留白", "首稿", "draft-album", "album", "首稿中搜索框压在最后一行上，背景的操作文字也透了出来。加高面板并调整底部空间，最后一个相册也能看清。"]
];

const el = id => document.getElementById(id);
const localPath = path => typeof localFiles === "undefined" ? path : localFiles[path];
const source = name => localPath("media/" + name + ".jpg");
const designs = [
  [
    "Beacon",
    "灯塔",
    "蓝布封面上嵌着一张海边的插画。浅色相框衬出红白灯塔，翻到书脊一侧，还能看见露出纸页的蓝书签。"
  ],
  [
    "Ribbon",
    "心迹",
    "胶片翻过一次，围出一颗心。外沿四个孔跟着弧线转动，亮面和暗面都来自同一条胶片。"
  ],
  [
    "Lens",
    "银盐",
    "把整个图标当作相机机身。拉近看，镜片上的一点暖光正对着弯弯的蓝色反光。"
  ],
  [
    "Muse",
    "眨眨",
    "猫的一只眼睛是镜头，另一只眼睛正在眨眼。下颌留出一道弯弯的相纸折痕。"
  ]
];
const variants = designs.map(([key]) => key);
const iconModes = [
  ["Default", "浅色"], ["Dark", "深色"],
  ["ClearLight", "透明浅色"], ["ClearDark", "透明深色"],
  ["TintedLight", "着色浅色"], ["TintedDark", "着色深色"]
];
let mode = 0;
const iconPath = key => localPath("images/Pixort" + key + "-" + iconModes[mode][0] + ".png");
const screens = Object.fromEntries(chapters.flatMap(([, rows]) => rows.map(([id, title, caption]) => [id, { title, caption }])));
const comparisons = [...variants.map(key => "icon-" + key), "icon-old"];
const pickerScreens = ["icon-picker", "icon-picker-dark", "icon-picker-se", "icon-switched", "icon-settings", "icon-picker-en", "icon-picker-xxl"];
const beaconScreens = ["icon-Beacon", "icon-beacon-dark", "icon-beacon-clear-light", "icon-beacon-clear-dark", "icon-beacon-tinted-light", "icon-beacon-tinted-dark"];
const homeScreens = ["springboard", "se-dark", "se-clear", "se-tint"];
designs.forEach(([key, title]) => {
  screens["icon-" + key] = {title: title + " · 主屏", caption: "iPhone SE · iOS 27.2。看底栏正中，左右切换比较四款新图标与原款「月岸」。"};
});
screens["icon-settings"] = {title: "设置里的入口", caption: "从挑片页打开「筛选与工具」，点右上方的设置按钮。外观下的「App 图标」显示当前名称和小图。"};
screens["icon-picker-en"] = {title: "英文小屏", caption: "iPhone SE 第三代，英文预览。轻点上方的关闭按钮，就能回到欢迎页。"};
screens["icon-picker-xxl"] = {title: "大字列表", caption: "小屏配合最大辅助字号时，图标和名称改为纵向排列，轻点底部按钮即可使用预览款。"};
screens["icon-picker-dark"] = {title: "深色预览", caption: "切换光线时，背景也会一起变化。切换预览不会更换已安装的图标。"};
screens["icon-picker-se"] = {title: "小屏上的灯塔", caption: "「当前」是正在使用的图标。描边标出正在预览的图标，点下方的「使用」才会更换。"};
screens["icon-switched"] = {title: "系统确认", caption: "iOS 已经换好图标。关闭这条系统提示后，「当前」会移到新图标上。"};
screens["icon-old"] = {title: "月岸 · 主屏", caption: "保留了上一版的月岸。喜欢两张相纸和月色，随时可以换回来。"};
beaconScreens.slice(1).forEach((id, n) => {
  screens[id] = {title: "灯塔 · " + iconModes[n + 1][1], caption: "iPhone SE · iOS 27.2 模拟器。下方正中是图甄。透明和着色会随壁纸与系统设置变化。"};
});
screens["icon-picker"] = {title: "选择 App 图标", caption: "点缩略图只是预览。确认使用后，主屏幕和图甄里的标志会一起更新。"};
screens.springboard = { title: "主屏 · 原色", caption: "iPhone 18 Pro 模拟器。第二排最右侧是图甄，点右箭头看不同的系统外观。" };
screens["se-dark"] = { title: "主屏 · 深色", caption: "iPhone SE 模拟器。石墨底色上，两张相纸交叠的地方仍能分辨出薄薄的边缘。" };
screens["se-clear"] = { title: "主屏 · 透明", caption: "iPhone SE 模拟器。透明外观会透出壁纸的蓝紫色，月亮和岸线保留亮边。" };
screens["se-tint"] = { title: "主屏 · 着色", caption: "iPhone SE 模拟器。在系统自定义面板选择青色，所有图标随主屏一起着色。" };

function screen(id) {
  const { title } = screens[id];
  const compact = ["oldest", "xl", "xl-review"].includes(id);
  const link = document.createElement("a");
  link.href = source(id);
  link.className = "screen" + (compact ? " se" : "");
  link.dataset.open = id;
  link.setAttribute("aria-label", "放大查看" + title);
  const image = new Image();
  image.loading = "lazy";
  image.width = compact ? 750 : 804;
  image.height = compact ? 1334 : 1748;
  image.src = link.href;
  image.alt = title;
  link.append(image);
  return link;
}

function textNode(tag, value) {
  const node = document.createElement(tag);
  node.textContent = value;
  return node;
}

let chapterIDs = [], editIDs = [];
function showChapter(i) {
  const rows = chapters[i][1];
  chapterIDs = rows.map(row => row[0]);
  el("photos").replaceChildren(...rows.map(([id, title, caption]) => {
    const figure = document.createElement("figure");
    const info = document.createElement("figcaption");
    info.append(textNode("strong", title), textNode("p", caption));
    figure.append(screen(id), info);
    return figure;
  }));
}

function showEdit(i) {
  const [title, version, earlier, final, why] = edits[i];
  editIDs = [earlier, final];
  screens[earlier] = { title: version + " · " + title, caption: why };
  el("comparison").replaceChildren(...editIDs.map((id, n) => {
    const figure = document.createElement("figure");
    figure.append(screen(id), textNode("figcaption", n ? "定稿" : version));
    return figure;
  }));
}

chapters.forEach(([title], i) => {
  const button = document.createElement("button");
  const number = textNode("span", String(i + 1).padStart(2, "0"));
  number.setAttribute("aria-hidden", "true");
  button.append(number, title);
  button.setAttribute("aria-controls", "photos");
  el("steps").append(button);
});

edits.forEach(([title, , , , body]) => {
  const button = document.createElement("button");
  const row = textNode("span", title);
  row.className = "row";
  row.insertAdjacentHTML("beforeend", '<svg aria-hidden="true"><use href="#arrow"/></svg>');
  const why = textNode("span", body);
  why.className = "why";
  button.append(row, why);
  button.setAttribute("aria-controls", "comparison");
  el("edits").append(button);
});

function selectOne(group, onChange) {
  const buttons = [...group.querySelectorAll("button")];
  function select(i) {
    buttons.forEach((button, n) => button.setAttribute("aria-pressed", String(i === n)));
    onChange(i, buttons[i]);
  }
  buttons.forEach((button, i) => {
    button.addEventListener("click", () => select(i));
    button.addEventListener("keydown", event => {
      const step = { ArrowRight: 1, ArrowLeft: -1 }[event.key];
      if (!step) return;
      event.preventDefault();
      const next = (i + step + buttons.length) % buttons.length;
      buttons[next].focus();
      select(next);
    });
  });
  select(0);
}

selectOne(el("steps"), showChapter);
selectOne(el("edits"), showEdit);
const studio = el("icon-studio");
const previewLighting = document.querySelector(".lighting").cloneNode(true);
document.querySelector(".proof-modes").append(previewLighting);

function changeMode(next) {
  mode = next;
  const shade = mode % 2;
  const family = Math.floor(mode / 2);
  studio.dataset.dark = String(!!shade);
  studio.dataset.material = ["original", "clear", "tinted"][family];
  function mark(list, active) {
    Array.from(list).forEach((button, i) => button.setAttribute("aria-pressed", String(i === active)));
  }
  document.querySelectorAll(".finishes").forEach(group => mark(group.children, family));
  document.querySelectorAll(".tones").forEach(group => mark(group.children, shade));
  el("lighting-description").textContent = [
    "点图标放大，查看 60、40、29 像素下的细节。",
    "透明版由系统渲染，上屏后会透出壁纸的颜色。",
    "着色版以蓝色和青色为例，实际色调由主屏设置决定。"
  ][family];
  document.querySelectorAll("[data-proof]").forEach((trigger, i) => {
    const [key, name] = designs[i];
    trigger.setAttribute("aria-label", "放大" + name + "图标，" + iconModes[mode][1]);
    trigger.querySelector("img").src = iconPath(key);
  });
  if (viewer.open && sequence === variants) showIcon(sequence[index]);
}
const viewer = el("viewer");
const imageButton = viewer.querySelector(".enlarge");
const stage = viewer.querySelector(".stage");
const proof = el("proof");
let sequence = [], index = 0;
for (const group of document.querySelectorAll(".lighting")) {
  selectOne(group.querySelector(".finishes"), i => changeMode(2 * i + mode % 2));
  selectOne(group.querySelector(".tones"), i => changeMode(2 * Math.floor(mode / 2) + i));
}
if (window.matchMedia("(prefers-color-scheme: dark)").matches) changeMode(1);

function zoom(active) {
  imageButton.setAttribute("aria-pressed", String(active));
  imageButton.setAttribute("aria-label", active ? "完整显示截图" : "放大截图");
  stage.scrollLeft = active ? (stage.scrollWidth - stage.clientWidth) / 2 : 0;
  stage.scrollTop = 0;
}

function showIcon(key) {
  const [, title, caption] = designs.find(([id]) => id === key);
  viewer.dataset.tone = mode % 2 ? "dark" : "light";
  el("viewer-title").textContent = title + " · " + iconModes[mode][1];
  el("caption").textContent = caption;
  el("proof-image").src = iconPath(key);
  el("proof-image").alt = title;
  const sizes = proof.querySelector(".samples");
  sizes.replaceChildren();
  for (const size of [60, 40, 29]) {
    const image = new Image(size, size);
    image.src = iconPath(key);
    image.alt = "";
    const item = document.createElement("figure");
    item.append(image, textNode("figcaption", size + " px"));
    sizes.append(item);
  }
}

function present(n) {
  index = (n + sequence.length) % sequence.length;
  const id = sequence[index];
  const isIcon = sequence === variants;
  proof.hidden = !isIcon;
  stage.hidden = isIcon;
  el("index").textContent = (index + 1) + " / " + sequence.length;
  if (isIcon) return showIcon(id);
  delete viewer.dataset.tone;
  const { title, caption } = sequence === beaconScreens && index === 0
    ? { title: "灯塔 · 浅色", caption: "从底栏正中的灯塔开始，左右切换，对照同一张壁纸上的六种外观。" }
    : screens[id];
  el("large").alt = title;
  el("large").src = source(id);
  el("viewer-title").textContent = title;
  el("caption").textContent = caption;
  zoom(false);
}

el("icons").addEventListener("click", event => {
  const trigger = event.target.closest("button[data-proof]");
  if (!trigger) return;
  sequence = variants;
  viewer.removeAttribute("data-alone");
  present(variants.indexOf(trigger.dataset.proof));
  viewer.showModal();
});

document.addEventListener("click", event => {
  const link = event.target.closest("a[data-open]");
  if (!link || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey || !viewer.showModal) return;
  event.preventDefault();
  sequence = link.closest("article") ? [link.dataset.open]
    : link.closest("#comparison") ? editIDs : link.closest("#photos") ? chapterIDs
    : link.hasAttribute("data-lighting") ? beaconScreens
    : pickerScreens.includes(link.dataset.open) ? pickerScreens
    : comparisons.includes(link.dataset.open) ? comparisons
    : homeScreens.includes(link.dataset.open) ? homeScreens : [link.dataset.open];
  viewer.toggleAttribute("data-alone", sequence.length === 1);
  const id = link.dataset.open;
  if (!screens[id]) {
    screens[id] = {
      title: link.querySelector("img")?.alt || link.textContent.trim() || "图甄",
      caption: "图甄 · iOS 27.2 模拟器"
    };
  }
  present(sequence.indexOf(id));
  viewer.showModal();
});
el("exit").onclick = () => viewer.close();
el("previous").onclick = () => present(index - 1);
el("next").onclick = () => present(index + 1);
imageButton.onclick = () => zoom(imageButton.getAttribute("aria-pressed") !== "true");
viewer.addEventListener("keydown", event => {
  if (event.defaultPrevented) return;
  if (event.key === "ArrowRight" || event.key === "ArrowLeft") {
    event.preventDefault();
    present(index + (event.key === "ArrowRight" ? 1 : -1));
  }
});

let down;
function swipePreviewStart(e) {
  if (imageButton.getAttribute("aria-pressed") === "true" && !stage.hidden) return;
  down = e.touches.length === 1 ? e.touches[0] : null;
}
function swipePreviewEnd(e) {
  if (!down || !e.changedTouches.length) return;
  const dx = e.changedTouches[0].clientX - down.clientX;
  const dy = e.changedTouches[0].clientY - down.clientY;
  if (Math.abs(dx) > Math.max(44, Math.abs(dy) * 1.5)) present(index + (dx < 0 ? 1 : -1));
  down = null;
}
for (const panel of [proof, stage]) {
  panel.addEventListener("touchstart", swipePreviewStart, { passive: true });
  panel.addEventListener("touchend", swipePreviewEnd, { passive: true });
  panel.addEventListener("touchcancel", () => { down = null; }, { passive: true });
}
