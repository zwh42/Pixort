"""Recount the December 2026 sample offline. No network, review text or user names."""
from collections import Counter
from csv import DictReader
from pathlib import Path
import re

HERE = Path(__file__).resolve().parent

PATTERNS = {'pricing': r'付费|收费|订阅|买断|续费|会员|价格|限免|免费|pay(?:ing|wall)?\b|subscri|price|free\b|charg(?:ed|es?)|trial|expensive|costs?|weekly',
    'promo': r'广告|弹窗|\bads?\b|advertis|commercials?',
    'filing': r'归档|未分类|相簿|分类|文件夹|加入相册|移入相册|分到相册|album|folder|categor[yi]',
    'progress': r'进度|历年|往年|每天|按月|按年|打卡|回忆|记忆|历史上的今天|整理过|断点|标记过|progress|memori|on this day|month|daily|streak|reset|resume|start over',
    'review': r'误删|误触|错删|待删|撤回|撤销|恢复|后悔|垃圾桶|没删|回收站|删错|预览|放大|确认删除|对比|review before|trash|accident|undo|recov|revert|double.check|preview|zoom|confirm|wrong (?:photo|one)|mistak|compar',
    'stability': r'闪退|闪屏|卡退|卡顿|太卡|很卡|死机|卡死|发烫|发热|掉电|耗电|加载|崩溃|打不开|转圈|黑屏|白屏|\bbug|crash|glitch|freez|froze|stuck|\bslow|loading|overheat|drains?|laggy|battery',
    'similar': r'相似|类似|重复|相同照片|similar|duplicate',
    'gesture': r'滑动|左滑|右滑|划动|左右划|手势|上滑|下滑|swip|gestur',
    'video': r'视频|实况|video|live photo',
    'favorites': r'收藏|保护|星标|favo[u]?rit|protect|heart',
    'privacy': r'隐私|上传|权限|privacy|permission|upload|access to'
}


def classify(title, content):
    """The original overlapping keyword screen, usable with a local copy of a feed."""
    text = title + " " + content
    return [key for key, pattern in PATTERNS.items() if re.search(pattern, text, flags=re.I)]


def read_rows(name):
    with (HERE / name).open(newline="", encoding="utf-8") as handle:
        return list(DictReader(handle))


def count():
    reviews = read_rows("review-evidence.csv")
    sources = read_rows("sources.csv")
    assert len({r["review_id"] for r in reviews}) == len(reviews)
    assert sum(int(r["reviews"]) for r in sources) == len(reviews)
    for source in sources:
        rows = [r for r in reviews if (r["app_id"], r["store"]) == (source["app_id"], source["store"])]
        assert len(rows) == int(source["reviews"]), source
    print("Apps", len({r["app_id"] for r in sources}), "screens", sum(int(r["screens_inspected"]) for r in sources))
    print("Apps with reviews", len({r["app_id"] for r in reviews}), "public reviews", len(reviews))
    for field in ("store", "stars"):
        print(field, Counter(r[field] for r in reviews))
    dates = [r["updated"] for r in reviews]
    print("Dates", min(dates), max(dates), "updated in 2026", sum(d.startswith("2026") for d in dates))
    for row in reviews:
        hits = set(row["keyword_hits"].split("|")) - {""}
        assert hits.issubset(PATTERNS)
        if hits & {"review", "favorites", "privacy"}:
            expected = "A"
        elif hits & {"filing", "gesture", "progress"}:
            expected = "B"
        else:
            expected = ""
        assert expected == row["batch"]
        assert bool(expected) == bool(row["topic"])
    print("theme,all,CN,US,1–3 stars,4–5 stars")
    for tag in PATTERNS:
        rows = [r for r in reviews if tag in r["keyword_hits"].split("|")]
        counts = Counter(r["store"] for r in rows)
        high = sum(int(r["stars"]) >= 4 for r in rows)
        print(tag, len(rows), counts["cn"], counts["us"], len(rows) - high, high, sep=",")
    print("pricing & ads", sum({"pricing", "promo"} <= set(r["keyword_hits"].split("|")) for r in reviews))
    for batch in ["A", "B"]:
        rows = [r for r in reviews if r["batch"] == batch]
        print(batch, len(rows), Counter(r["topic"] for r in rows))
        print(batch, "4–5 stars", Counter(r["topic"] for r in rows if int(r["stars"]) >= 4))
    print("UI: signal,total,CN,US,1–3 stars,4–5 stars,apps,outside A/B,no keyword")
    signals = ("look", "icon", "frame", "controls")
    for row in reviews:
        values = row["ui_signals"].split("|")
        assert values == ["none"] or values == [s for s in signals if s in values]
    for name in (*signals, "any"):
        matches = [r for r in reviews if r["ui_signals"] != "none"
                   and (name == "any" or name in r["ui_signals"].split("|"))]
        cn = sum(r["store"] == "cn" for r in matches)
        high = sum(int(r["stars"]) >= 4 for r in matches)
        print(name, len(matches), cn, len(matches) - cn, len(matches) - high, high,
              len({r["app_id"] for r in matches}), sum(not r["batch"] for r in matches),
              sum(not r["keyword_hits"] for r in matches), sep=",")
        if name == "icon":
            print("App icons", [(r["store"], r["app"], r["review_id"]) for r in matches])
    print("No explicit UI signal", sum(r["ui_signals"] == "none" for r in reviews))


if __name__ == "__main__":
    count()
