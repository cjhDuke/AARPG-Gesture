"""A/B benchmark and equivalence check for segment.py implementations.

Example:
  python gesture/tests/bench_segment.py --baseline-segment old_segment.py recordings/a.avi recordings/b.avi
"""
import argparse
import copy
import hashlib
import importlib.util
import json
import os
import sys
import time

import cv2
import numpy as np

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, HERE)
import features
from recorder import load_sidecar
from tracker import GestureDebouncer
from segment import Segmenter as CurrentSegmenter


def load_baseline(path):
    spec = importlib.util.spec_from_file_location("baseline_segment", path)
    mod = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = mod
    spec.loader.exec_module(mod)
    return mod.Segmenter


def parse_range(value):
    a, b = (int(x) for x in value.split("-", 1))
    return a, b


def read_video(path, cfg, roi_arg):
    meta, bg = load_sidecar(path)
    meta = meta or {}
    roi_i = roi_arg if roi_arg is not None else int(meta.get("roi_index", 0))
    roi = cfg["roi_presets"][roi_i % len(cfg["roi_presets"])]
    cap = cv2.VideoCapture(path)
    frames = []
    while True:
        ok, frame = cap.read()
        if not ok:
            break
        if not meta.get("mirrored"):
            frame = cv2.flip(frame, 1)
        frames.append(frame[roi["y"]:roi["y"] + roi["h"], roi["x"]:roi["x"] + roi["w"]])
    cap.release()
    if not frames:
        raise ValueError("读不到录像帧: " + path)
    return frames, meta, bg, roi_i


def result_arrays(result):
    """Return all ndarray result fields, including the primary mask."""
    if isinstance(result, np.ndarray):
        return {"mask": result}
    fields = getattr(result, "__dict__", {})
    return {k: v for k, v in fields.items() if isinstance(v, np.ndarray)}


def compare_results(a, b, frame_index):
    aa, bb = result_arrays(a), result_arrays(b)
    if aa.keys() != bb.keys():
        return {"frame": frame_index, "reason": "array fields differ", "baseline": sorted(aa), "current": sorted(bb)}
    for name in aa:
        x, y = aa[name], bb[name]
        if x.shape != y.shape or x.dtype != y.dtype:
            return {"frame": frame_index, "field": name, "reason": "shape/dtype differ", "baseline": [x.shape, str(x.dtype)], "current": [y.shape, str(y.dtype)]}
        if x.tobytes() != y.tobytes():
            delta = np.abs(x.astype(np.float64) - y.astype(np.float64))
            return {"frame": frame_index, "field": name, "reason": "bytes differ", "max_abs_delta": float(delta.max()), "different_values": int(np.count_nonzero(x != y))}
    return None


def run_pair(segmenters, order, frames):
    elapsed = {name: [] for name in order}
    for frame in frames:
        for name in order:
            segmenter = segmenters[name]
            start = time.perf_counter_ns()
            segmenter.process(frame)
            elapsed[name].append((time.perf_counter_ns() - start) / 1e6)
    return elapsed


def fresh_segmenter(cls, cfg, bg, frames, warmup):
    seg = cls(copy.deepcopy(cfg))
    seg.set_background(bg.copy())
    # Warm up an independent instance so measured state always starts untouched.
    if warmup:
        warm = cls(copy.deepcopy(cfg))
        warm.set_background(bg.copy())
        for frame in frames[:warmup]:
            warm.process(frame)
    return seg


def compare_replay(baseline_cls, cfg, bg, frames):
    base = fresh_segmenter(baseline_cls, cfg, bg, frames, 0)
    curr = fresh_segmenter(CurrentSegmenter, cfg, bg, frames, 0)
    deb = {"baseline": GestureDebouncer(cfg), "current": GestureDebouncer(cfg)}
    previous = {"baseline": [None, None], "current": [None, None]}
    raw_switches = {"baseline": [], "current": []}
    stable_switches = {"baseline": [], "current": []}
    mismatch = None
    bg_mismatch = None
    for i, frame in enumerate(frames):
        rb, rc = base.process(frame), curr.process(frame)
        if mismatch is None:
            mismatch = compare_results(rb, rc, i)
        if bg_mismatch is None and base.bg.tobytes() != curr.bg.tobytes():
            delta = np.abs(base.bg.astype(np.float64) - curr.bg.astype(np.float64))
            bg_mismatch = {"frame": i, "max_abs_delta": float(delta.max()),
                           "different_values": int(np.count_nonzero(base.bg != curr.bg))}
        for label, res in (("baseline", rb), ("current", rc)):
            ft = features.extract(res.mask, cfg)
            stable = deb[label].update(ft.gesture, ft.edge, confident_fist=ft.confident_fist)
            if previous[label][0] is not None and ft.gesture != previous[label][0]:
                raw_switches[label].append(i)
            if previous[label][1] is not None and stable != previous[label][1]:
                stable_switches[label].append(i)
            previous[label] = [ft.gesture, stable]
            if label == "baseline":
                base_class = (ft.gesture, stable)
            elif mismatch is None and base_class != (ft.gesture, stable):
                mismatch = {"frame": i, "reason": "raw/stable classification differs",
                            "baseline": {"raw": base_class[0], "stable": base_class[1]},
                            "current": {"raw": ft.gesture, "stable": stable}}
        if mismatch is None and (rb.has_hand != rc.has_hand or rb.area != rc.area):
            mismatch = {"frame": i, "reason": "scalar result fields differ",
                        "baseline": {"has_hand": rb.has_hand, "area": rb.area},
                        "current": {"has_hand": rc.has_hand, "area": rc.area}}
    if bg_mismatch:
        mismatch = mismatch or {"field": "background", **bg_mismatch}
    return {"equivalent": mismatch is None, "first_difference": mismatch,
            "background_difference": bg_mismatch, "raw_switch_frames": raw_switches,
            "stable_switch_frames": stable_switches}


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--baseline-segment", required=True)
    p.add_argument("--config", default=os.path.join(HERE, "config.json"))
    p.add_argument("--roi", type=int)
    p.add_argument("--bg-frames", action="append", default=[], metavar="VIDEO=START-END",
                   help="override background from video frames; may repeat, e.g. 162733.avi=575-590")
    p.add_argument("--warmup", type=int, default=30)
    p.add_argument("--rounds", type=int, default=3, help="paired timing rounds; 0 checks equivalence only")
    p.add_argument("--json", action="store_true", help="emit machine-readable JSON")
    p.add_argument("videos", nargs="+")
    args = p.parse_args()
    if args.rounds < 0 or args.warmup < 0:
        p.error("--rounds and --warmup must be nonnegative")
    with open(args.config, encoding="utf-8") as f:
        cfg = json.load(f)
    baseline_cls = load_baseline(args.baseline_segment)
    overrides = dict(item.split("=", 1) for item in args.bg_frames)
    canonical = (("baseline", "current"), ("current", "baseline"), ("baseline", "current"))
    order_names = ("AB", "BA", "AB")
    orders = [canonical[i % 3] for i in range(args.rounds)]
    timing_ipp = cv2.ipp.useIPP()
    report = {"round_order": [order_names[i % 3] for i in range(args.rounds)], "timing_ipp": timing_ipp,
              "validation_ipp": False, "videos": []}
    for video in args.videos:
        frames, meta, side_bg, roi_i = read_video(video, cfg, args.roi)
        override = overrides.get(os.path.basename(video))
        bg = None
        if override:
            a, b = parse_range(override)
            prep = CurrentSegmenter(cfg)
            bg = np.median(np.stack([prep._preprocess(f) for f in frames[a:b + 1]]), axis=0).astype(np.float32)
        else:
            bg = side_bg
        if bg is None or bg.shape != frames[0].shape:
            raise ValueError(f"{video}: 无可用背景或尺寸不符；按需传 --bg-frames {os.path.basename(video)}=575-590")

        # Reinitialize for each pass; warm-up uses a separate clone-like instance and
        # never consumes any of the measured segmenter's temporal state.
        timings = {"baseline": [], "current": []}
        for order in orders:
            classes = {"baseline": baseline_cls, "current": CurrentSegmenter}
            segmenters = {name: fresh_segmenter(classes[name], cfg, bg, frames, args.warmup) for name in order}
            for name, elapsed in run_pair(segmenters, order, frames).items():
                timings[name].append(elapsed)
        # IPP can round chroma values at the threshold differently, even for A/A.
        # Keep shipping settings for timings and use the same reference math for both replays.
        cv2.ipp.setUseIPP(False)
        try:
            verification = compare_replay(baseline_cls, cfg, bg, frames)
        finally:
            cv2.ipp.setUseIPP(timing_ipp)
        summary = {}
        for label, rounds in timings.items():
            if not rounds:
                continue
            pooled = [x for rnd in rounds for x in rnd]
            summary[label] = {"rounds_ms": [{"p50": float(np.percentile(r, 50)), "p95": float(np.percentile(r, 95))} for r in rounds],
                              "all_p50_ms": float(np.percentile(pooled, 50)), "all_p95_ms": float(np.percentile(pooled, 95))}
        report["videos"].append({"video": video, "frames": len(frames), "roi_index": roi_i,
                                 "background_sha256": hashlib.sha256(np.ascontiguousarray(bg).tobytes()).hexdigest(),
                                 "timing": summary, **verification})
    if args.json:
        print(json.dumps(report, ensure_ascii=False, indent=2, default=str))
    else:
        order = "/".join(report["round_order"])
        print(f"计时顺序 {order}（仅含 process）" if order else "仅逐帧等价检查")
        for v in report["videos"]:
            print(f"{v['video']}: {v['frames']} 帧，等价={v['equivalent']}")
            for k, x in v["timing"].items():
                print(f"  {k}: P50 {x['all_p50_ms']:.3f} ms, P95 {x['all_p95_ms']:.3f} ms")
            if v["first_difference"]:
                print("  首个差异:", v["first_difference"])
    return 0 if all(v["equivalent"] for v in report["videos"]) else 1


if __name__ == "__main__":
    raise SystemExit(main())
