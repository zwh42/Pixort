"""Build read.html and a self-contained preview from the local design notes.

Requires beautifulsoup4 and Markdown. Pass --icons after running
swift scripts/generate_app_icon.swift --choices --all to package the four
new Icon Composer documents with their six master renditions.
"""
import argparse
import base64
import io
import json
import mimetypes
import struct
import zipfile
from pathlib import Path
from tempfile import TemporaryDirectory

from bs4 import BeautifulSoup
from markdown import markdown

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
PORTABLE = ROOT / "build/Studio/Delivery/Pixort-Preview.html"
CHAPTERS = {
    "README.md": ("overview", "改版记录"),
    "ICON-RESEARCH.md": ("icons-study", "图标调研"),
    "RESEARCH.md": ("study", "用户反馈"),
    "ASSETS.md": ("materials", "素材来源"),
    "VALIDATION.md": ("checks", "验证记录"),
}
GALLERY = "index.html"
BOOK = "read.html"


def source(path):
    return (HERE / path).read_text(encoding="utf-8")


def data_url(name):
    path = (HERE / name).resolve()
    assert path.is_relative_to(ROOT) and path.exists(), path
    if path.is_dir():
        assert path.suffix == ".icon" and path.parent == ROOT / "PhotoOrganize/Resources"
        output = io.BytesIO()
        with zipfile.ZipFile(output, "w", compression=zipfile.ZIP_DEFLATED) as package:
            for child in sorted(path.rglob("*")):
                if child.is_file() and not child.name.startswith("."):
                    assert child.resolve().is_relative_to(path)
                    package.write(child, child.relative_to(path.parent))
        content, mime = output.getvalue(), "application/zip"
    else:
        content = path.read_bytes()
        mime = mimetypes.guess_type(name)[0] if path.suffix in {".png", ".jpg", ".svg"} else None
    return "data:" + (mime or "application/octet-stream") + ";base64," + base64.b64encode(content).decode()


def article(soup, filename):
    key = CHAPTERS[filename][0]
    part = soup.new_tag("article", id=key, attrs={"class": "reader wrap", "tabindex": "-1"})
    nav = soup.new_tag("nav", attrs={"class": "index", "aria-label": "图册章节"})
    for slug, caption in [("top", "← 图册"), *CHAPTERS.values()]:
        a = soup.new_tag("a", href=GALLERY if slug == "top" else "#" + slug)
        if slug == key:
            a["aria-current"] = "page"
        a.string = caption
        nav.append(a)
    part.append(nav)
    body = BeautifulSoup(markdown(source(filename), extensions=["fenced_code", "tables"]), "html.parser")
    # Keep both phrases intact on narrow phones.
    if key == "icons-study":
        first, second = body.h1.get_text().split("，", 1)
        body.h1.clear()
        body.h1.append(first + "，")
        phrase = soup.new_tag("span")
        phrase.string = second
        body.h1.append(phrase)
    for h in body.select("h2,h3"):
        h["id"] = key + "~" + "-".join(h.get_text(strip=True).split())
    for table in body.select("table"):
        headings = [th.get_text(strip=True) for th in table.select("th")]
        if not table.find("img") and len(headings) in (3, 5):
            table["data-layout"] = "products" if len(headings) == 5 else "notes"
            table["role"] = "table"
            for row in table.select("tr"):
                row["role"] = "row"
                for cell in row.select("th"):
                    cell["role"] = "columnheader"
                for label, cell in zip(headings, row.select("td")):
                    cell["role"] = "cell"
                    cell["data-label"] = label
        table.wrap(soup.new_tag("div", attrs={"class": "tabular", "tabindex": "0", "role": "region",
                                              "aria-label": "对照表，窄屏下可横向滚动"}))
    for image in body.select("img"):
        image["loading"] = "lazy"
    part.append(body)
    footer = soup.new_tag("div", attrs={"class": "bottom"})
    top = soup.new_tag("a", href="#" + key)
    top.string = "回到本篇开头 ↑"
    footer.append(top)
    part.append(footer)
    return part


# The same fragment names work in the linked gallery and in the single file.
NAVIGATE = """
const startingTitle = document.title;
function readChapter() {
  let hash = location.hash.slice(1);
  try { hash = decodeURIComponent(hash); } catch { hash = ""; }
  const gallery = document.getElementById("exhibit");
  const target = document.getElementById(hash.split("~")[0]);
  const active = target?.matches("article.reader") ? target : gallery ? null : document.querySelector("article.reader");
  if (gallery) gallery.hidden = Boolean(active);
  document.querySelectorAll("article.reader").forEach(page => page.hidden = page !== active);
  document.title = active ? active.querySelector("h1").textContent.replace(/^图甄 · /, "") + " · 图甄" : startingTitle;
  document.querySelector("dialog[open]")?.close();
  if (active) {
    active.focus({preventScroll: true});
    const section = hash.includes("~") && document.getElementById(hash);
    if (section) section.scrollIntoView({behavior: "instant"});
    else window.scrollTo({top: 0, behavior: "instant"});
  } else if (target) {
    target.scrollIntoView();
  }
}
window.addEventListener("hashchange", readChapter);
readChapter();
"""

INIT_ASSETS = """
for (const element of document.querySelectorAll("[data-file]")) {
  const file = localFiles[element.dataset.file];
  if (!file) throw new Error("Missing local asset " + element.dataset.file);
  if (element.tagName === "IMG") element.src = file;
  else element.href = file;
}
for (const link of document.querySelectorAll("a[data-open]")) {
  link.href = source(link.dataset.open);
  link.download = link.dataset.open + ".jpg";
}
changeMode(mode);
"""


def export(portable):
    if portable:
        doc = BeautifulSoup(source(GALLERY), "html.parser")
        doc.select_one('link[rel="stylesheet"]').decompose()
        doc.select_one('script[src="gallery.js"]').decompose()
        doc.select_one("noscript").string = "单文件图册需要启用 JavaScript。"
        css = doc.new_tag("style")
        css.string = source("gallery.css") + "\n" + source("reader.css")
        doc.head.append(css)
        wrapper = doc.new_tag("div", id="exhibit")
        for child in list(doc.main.contents):
            wrapper.append(child.extract())
        doc.main.append(wrapper)
    else:
        doc = BeautifulSoup("""<!doctype html>
<!-- Generated from the five local Markdown files by export_preview.py. -->
<html lang="zh-Hans"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="light dark">
<title>图甄 Pixort · 设计记录</title>
<link rel="icon" href="images/PixortBeacon-Default.png">
<link rel="stylesheet" href="gallery.css"><link rel="stylesheet" href="reader.css">
</head><body><main></main></body></html>""", "html.parser")

    for name in CHAPTERS:
        doc.main.append(article(doc, name))
    files = {}
    if portable:
        for folder in ["media", "images"]:
            for path in sorted((HERE / folder).iterdir()):
                if path.suffix in (".jpg", ".png"):
                    key = str(path.relative_to(HERE))
                    files[key] = data_url(key)
        icon = doc.select_one('link[rel="icon"]')
        icon["href"] = files[icon["href"]]

    for a in doc.select("a[href]"):
        path, _, fragment = a["href"].partition("#")
        if not path:
            continue
        if path.startswith("https://"):
            a["target"], a["rel"] = "_blank", "noopener noreferrer"
        elif path == GALLERY:
            if portable:
                a["href"] = "#top"
        elif path == BOOK:
            a["href"] = "#" + fragment
        elif path in CHAPTERS:
            a["href"] = "#" + CHAPTERS[path][0] + ("~" + fragment if fragment else "")
        elif portable and path.startswith("media/"):
            a["data-open"] = Path(path).stem
            a["href"] = "#"
        elif portable or path.endswith(".icon/"):
            if path not in files:
                files[path] = data_url(path)
            a["download"] = Path(path).name + (".zip" if path.endswith("/") else "")
            if portable:
                a["href"], a["data-file"] = "#", path
            else:
                a["href"] = files[path]
        else:
            assert (HERE / path).is_file(), path

    for img in doc.select("img[src]"):
        assert (HERE / img["src"]).is_file(), img["src"]
        if portable:
            img["data-file"] = img["src"]
            del img["src"]

    script = doc.new_tag("script")
    if portable:
        registry = "const localFiles=" + json.dumps(files, separators=(",", ":")) + ";\n"
        script.string = registry + source("gallery.js") + INIT_ASSETS + NAVIGATE
    else:
        script.string = NAVIGATE
    doc.body.append(script)
    for link in doc.select('a[href^="#"]'):
        if len(link["href"]) > 1:
            assert doc.find(id=link["href"][1:]), link["href"]
    html = str(doc)
    assert not any(value in html for value in ["/Users/", "file://", "http://localhost:"])
    target = PORTABLE if portable else HERE / BOOK
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(html, encoding="utf-8")
    print(target.name, target.stat().st_size, "bytes,", len(doc.select("article")), "articles")


def icon_archive():
    icons = [
        ("01 Beacon", "AppIcon", "PixortBeacon"),
        ("02 Keepsake", "PixortRibbon", "PixortRibbon"),
        ("03 Silver", "PixortLens", "PixortLens"),
        ("04 Wink", "PixortMuse", "PixortMuse"),
    ]
    modes = ["Default", "Dark", "ClearLight", "ClearDark", "TintedLight", "TintedDark"]
    resources = ROOT / "PhotoOrganize/Resources"
    renders = ROOT / "build/Pixort-Icon-Exports"
    folder = Path("Pixort Icons")
    files = {}
    for title, name, prefix in icons:
        doc = resources / (name + ".icon")
        spec = json.loads((doc / "icon.json").read_text(encoding="utf-8"))
        layers = {layer["image-name"] for group in spec["groups"] for layer in group["layers"]}
        if layers != {p.name for p in (doc / "Assets").iterdir() if p.suffix.lower() in {".svg", ".png"}}:
            raise ValueError(f"Check image layers in {doc}")
        for path in [doc / "icon.json", *(doc / "Assets" / n for n in sorted(layers))]:
            files[folder / title / path.relative_to(resources)] = path
        for mode in modes:
            path = renders / f"{prefix}-{mode}.png"
            if not path.is_file():
                raise FileNotFoundError(f"Missing {path}. Run swift scripts/generate_app_icon.swift --choices --all")
            with path.open("rb") as image:
                header = image.read(24)
            if header[:8] != b"\x89PNG\r\n\x1a\n" or header[12:] != b"IHDR" + struct.pack(">II", 1024, 1024):
                raise ValueError(f"Expected a 1024 × 1024 PNG for {path}")
            files[folder / title / "PNG" / path.name] = path
    files[folder / "01-Choices.jpg"] = HERE / "images/choices.jpg"
    files[folder / "02-Appearances.jpg"] = HERE / "images/six-appearances.jpg"
    files[folder / "03-Home-Screen.jpg"] = HERE / "images/on-screen.jpg"
    save_package("Pixort-Icons.zip", folder, files, source("icon-guide.txt"))

    # Keep the shipping artwork separate from the optional icon collection.
    beacon = Path("Pixort Beacon")
    primary = folder / icons[0][0]
    selected = {beacon / key.relative_to(primary): path for key, path in files.items()
                if primary in key.parents}
    selected[beacon / "Home.jpg"] = HERE / "media/icon-Beacon.jpg"
    selected[beacon / "Preview.jpg"] = HERE / "media/icon-picker.jpg"
    save_package("Pixort-Beacon.zip", beacon, selected, source("beacon-guide.txt"))


def save_package(filename, folder, files, guide):
    target = PORTABLE.with_name(filename)
    # Leave the last working package in place until the new one passes verification.
    with TemporaryDirectory(dir=target.parent) as tmp:
        archive = Path(tmp) / target.name
        with zipfile.ZipFile(archive, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as package:
            package.writestr(str(folder / "Readme.txt"), guide)
            for key, path in files.items():
                package.write(path, str(key))
        with zipfile.ZipFile(archive) as package:
            for key, path in files.items():
                if package.read(str(key)) != path.read_bytes():
                    raise ValueError(f"Mismatched source in archive for {path}")
        archive.replace(target)
    print(target.name, target.stat().st_size, "bytes,", len(files) + 1, "files")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--icons", action="store_true", help="also package existing Icon Composer exports")
    options = parser.parse_args()
    export(portable=False)
    export(portable=True)
    if options.icons:
        icon_archive()
