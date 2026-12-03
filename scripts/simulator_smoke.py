#!/usr/bin/env python3
"""Exercise only the app's demo library on an explicitly selected test simulator."""
import argparse
import json
import subprocess
import time
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument("--udid", required=True)
parser.add_argument("--idb", default=str(Path.home() / ".local/bin/idb"))
parser.add_argument("--simctl", default="/Library/Developer/PrivateFrameworks/CoreSimulator.framework/Versions/A/Resources/bin/simctl")
args = parser.parse_args()
bundle = "com.photoorganize.prototype"
root = Path(__file__).resolve().parents[1]
shots = root / "docs/screenshots"
shots.mkdir(parents=True, exist_ok=True)
checks = []

def run(*command, check=True):
    return subprocess.run(command, text=True, capture_output=True, timeout=20, check=check).stdout

def tap_point(x, y):
    # idb's instantaneous default touch is intermittently ignored by iOS 26
    # switches. A 150 ms contact was verified against both screenshot and AXValue.
    run(args.idb, "ui", "tap", str(round(x)), str(round(y)), "--duration", "0.15", "--udid", args.udid)
    time.sleep(0.25)

def snapshot():
    return json.loads(run(args.idb, "ui", "describe-all", "--udid", args.udid, "--json"))

def wait_for(predicate, description):
    deadline = time.monotonic() + 12
    while time.monotonic() < deadline:
        elements = snapshot()
        matches = [e for e in elements if predicate(e)]
        if matches:
            return matches[0]
        time.sleep(0.2)
    raise AssertionError(description + ": " + str([e.get("AXLabel") for e in elements]))

def element(identifier=None, label=None):
    return wait_for(lambda e: e.get("AXUniqueId") == identifier if identifier else e.get("AXLabel") == label,
                    identifier or label)

def tap(identifier=None, label=None):
    # The installed idb/CoreSimulator omits iOS 26 segmented-control children.
    # Its container bounds are exposed; use the visually verified second segment.
    if label == "批量":
        elements = snapshot()
        matches = [e for e in elements if e.get("AXLabel") == label]
        if not matches:
            f = element("workspace.mode")["frame"]
            tap_point(f["x"] + f["width"] * .75, f["y"] + f["height"] / 2)
            return
    if label == "取消":
        time.sleep(0.5)
        elements = snapshot()
        if not any(e.get("AXLabel") == label for e in elements):
            dismiss = next((e for e in elements if e.get("AXUniqueId") == "PopoverDismissRegion"), None)
            if dismiss:
                f = dismiss["frame"]
                tap_point(f["x"] + 20, f["y"] + f["height"] - 100)
                return
    e = element(identifier, label)
    # Observe again after the standard navigation/presentation transition settles.
    time.sleep(0.35)
    e = element(identifier, label)
    assert e.get("enabled", True), f"disabled: {identifier or label}"
    f = e["frame"]
    x = f["x"] + f["width"] / 2
    if e.get("subrole") == "AXSwitch":
        x = f["x"] + f["width"] - 42
    tap_point(x, f["y"] + f["height"] / 2)

def expect(text):
    wait_for(lambda e: text in (e.get("AXLabel") or ""), text)

def record(name):
    checks.append(name)
    print("PASS", name, flush=True)

def shot(name):
    run(args.simctl, "io", args.udid, "screenshot", str(shots / name))
    (shots / (Path(name).stem + ".ax.json")).write_text(json.dumps(snapshot(), ensure_ascii=False, indent=2))

def restart(reset=False):
    run(args.simctl, "terminate", args.udid, bundle, check=False)
    command = [args.simctl, "launch", args.udid, bundle]
    if reset:
        command.append("--reset-demo")
    run(*command)
    wait_for(lambda e: e.get("AXUniqueId") in {"home.swipe", "recovery.later"}, "Home or recovery sheet")
    if reset:
        element("home.swipe")
        expect("演示图库")


def main():
    restart(reset=True)
    shot("ios-home.png")
    tap("home.swipe")
    tap("category.duplicates")
    expect("2 项照片")
    shot("ios-scope.png")
    tap("scope.start")
    element("swipe.delete")
    shot("ios-swipe.png")
    tap("swipe.delete")
    expect("已决定 1 / 2")
    tap("workspace.undo")
    expect("已决定 0 / 2")
    record("逐张待删与撤销")
    tap("swipe.keep")
    expect("已决定 1 / 2")
    tap("swipe.delete")
    expect("本轮已看完")
    tap(label="批量")
    expect("已选待删")
    shot("ios-batch.png")
    record("保留/待删决定在双模式间共享")
    tap("workspace.review")
    expect("处理 1 项演示照片")
    tap("review.simulateFailure")
    wait_for(lambda e: e.get("AXUniqueId") == "review.simulateFailure" and e.get("AXValue") == "1", "Failure switch did not turn on")
    tap("review.commit")
    tap(label="确认处理")
    expect("处理暂未完成")
    tap(label="知道了")
    expect("处理 1 项演示照片")
    record("处理失败保留原选择")
    restart()
    element("recovery.later")
    expect("上次还有 1 项待删")
    shot("ios-recovery.png")
    tap("recovery.later")
    element("home.swipe")
    expect("1 项待删")
    tap("home.resume")
    expect("已选待删")
    tap("workspace.review")
    expect("处理 1 项演示照片")
    record("进程重启恢复任务、模式和待删项")
    tap("BackButton")
    expect("已选待删")
    tap("BackButton")
    element("home.swipe")
    assert not any(e.get("AXUniqueId") == "recovery.later" for e in snapshot())
    record("启动恢复提示可稍后且同进程只出现一次")
    restart()
    element("recovery.review")
    tap("recovery.review")
    element("review.commit")
    expect("处理 1 项演示照片")
    record("启动恢复提示可直接打开待删清单")
    tap("review.commit")
    tap(label="取消")
    expect("处理 1 项演示照片")
    record("取消确认不清空选择")
    shot("ios-review.png")
    tap("review.commit")
    tap(label="确认处理")
    expect("已从演示图库移除 1 项")
    expect("没有待删照片")
    shot("ios-result.png")
    record("仅处理确认的演示项并报告结果")
    restart(reset=True)
    (root / "build/simulator-smoke.json").write_text(json.dumps({"passed": checks, "count": len(checks), "source": "demo", "udid": args.udid}, ensure_ascii=False, indent=2))
    print("Restored initial demo state.", flush=True)


if __name__ == "__main__":
    try:
        main()
    except Exception:
        shot("ios-smoke-failure.png")
        raise
