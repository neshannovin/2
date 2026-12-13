#!/usr/bin/env python3
"""
Shavix - automatic detection of burned-in watermark / promo text on the picture-word clips.

Idea
----
A watermark ("www.amirrezaeeeeee.com", "instagram:amirrezaeeeeee", ...) is the only thing
that sits at exactly the same pixels in (almost) every clip, while film content, camera
motion and film subtitles change from clip to clip.

  1. For each sampled clip:  edge map of every sampled frame  ->  per-pixel *edge persistence*
     (median over time). Persistent edges = static things in that clip (watermark, static
     scene, a subtitle line that stays for the whole short clip).
  2. Across clips (grouped by set + resolution): the fraction of clips in which a pixel is a
     persistent edge. Only overlay text that is identical in many clips gets a high value;
     scenes and subtitles (different words, different positions) average out.
  3. Threshold -> merge letters into text lines -> boxes (normalised 0..1, padded).

Output: assets/clips/watermark_mask.json  (read by the app: lib/data/watermark.dart)
        plus debug images (heat map + boxes) for a visual check.

Works on Windows / Linux / macOS:   pip install opencv-python-headless numpy
    python tools/watermark/detect_watermark.py                 # download a sample and detect
    python tools/watermark/detect_watermark.py --local DIR     # use already downloaded clips
"""
import argparse
import concurrent.futures as cf
import datetime as dt
import hashlib
import json
import os
import random
import sys
import tempfile
import urllib.parse
import urllib.request

import cv2
import numpy as np

AW = 640  # analysis width (height follows the aspect ratio)


def log(*a):
    print(*a, flush=True)


# ----------------------------------------------------------------------------- input
def load_clips(json_path):
    data = json.load(open(json_path, encoding="utf-8"))
    out = []
    for s in data["sets"]:
        for l in s["lessons"]:
            for w in l["words"]:
                for c in w["c"]:
                    out.append((s["id"], c[1]))
    return out


def download(url, folder, timeout=40):
    name = hashlib.md5(url.encode()).hexdigest()[:16] + ".mp4"
    path = os.path.join(folder, name)
    if os.path.exists(path) and os.path.getsize(path) > 10000:
        return path
    try:
        host = urllib.parse.urlparse(url)
        req = urllib.request.Request(url, headers={
            "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36",
            "Referer": f"{host.scheme}://{host.netloc}/", "Accept": "*/*"})
        with urllib.request.urlopen(req, timeout=timeout) as r, open(path, "wb") as f:
            f.write(r.read())
        return path if os.path.getsize(path) > 10000 else None
    except Exception as e:  # noqa
        log("  download failed:", url[-70:], e)
        return None


# ----------------------------------------------------------------------------- per clip
def clip_features(path, frames=28):
    """Returns (persistent-edge map 0..1, (src_w, src_h)) or None."""
    cap = cv2.VideoCapture(path)
    if not cap.isOpened():
        return None
    n = int(cap.get(cv2.CAP_PROP_FRAME_COUNT) or 0)
    sw = int(cap.get(cv2.CAP_PROP_FRAME_WIDTH) or 0)
    sh = int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT) or 0)
    if sw <= 0 or sh <= 0:
        cap.release()
        return None
    ah = max(2, int(round(AW * sh / sw)))
    want = set(np.linspace(0, max(0, n - 1), num=min(frames, max(1, n))).astype(int).tolist()) if n > 0 else None
    edges = []
    k = 0
    while True:
        ok, fr = cap.read()
        if not ok:
            break
        if want is None or k in want:
            g = cv2.cvtColor(cv2.resize(fr, (AW, ah), interpolation=cv2.INTER_AREA), cv2.COLOR_BGR2GRAY).astype(np.float32)
            gx = cv2.Sobel(g, cv2.CV_32F, 1, 0, ksize=3)
            gy = cv2.Sobel(g, cv2.CV_32F, 0, 1, ksize=3)
            edges.append(cv2.magnitude(gx, gy))
            if want is not None and len(edges) >= len(want):
                break
        k += 1
    cap.release()
    if len(edges) < 6:
        return None
    e = np.stack(edges)
    # an edge counts as persistent when it is present in at least ~75% of the sampled frames
    per = np.percentile(e, 25, axis=0)
    return (per > 55).astype(np.float32), (sw, sh)


# ----------------------------------------------------------------------------- per group
def boxes_from_frequency(freq, min_clips_ratio):
    h, w = freq.shape
    # Identical overlay text gives *crisp* letter shapes in the frequency map (strokes ~0.8, gaps ~0).
    # Film subtitles share a baseline but not the words, so they only form a smooth band.
    # Contrast is measured along the text line (horizontal window): subtitle baselines are long
    # horizontal ridges with no contrast along x, real overlay letters alternate stroke/gap.
    kh = np.ones((1, 9), np.uint8)
    crisp = cv2.dilate(freq, kh) - cv2.erode(freq, kh)
    hot = freq >= min_clips_ratio
    mask = (hot & (crisp >= 0.62 * freq)).astype(np.uint8) * 255
    # remove lone pixels, then glue letters of one text line together
    mask = cv2.morphologyEx(mask, cv2.MORPH_OPEN, np.ones((2, 2), np.uint8))
    kx = max(9, w // 40)
    line = cv2.morphologyEx(mask, cv2.MORPH_CLOSE, cv2.getStructuringElement(cv2.MORPH_RECT, (kx, max(3, h // 90))))
    line = cv2.dilate(line, np.ones((3, 3), np.uint8))
    n, lab, st, _ = cv2.connectedComponentsWithStats(line, 8)
    boxes = []
    for i in range(1, n):
        x, y, bw, bh, area = st[i]
        if area < 60 or bw < w * 0.03 or bh < h * 0.012:
            continue
        if bh > h * 0.30 or bw > w * 0.85 or bw * bh > w * h * 0.18:
            continue  # far too big for overlay text
        if bh < h * 0.03 and bw > w * 0.55:
            continue  # thin long line = letterbox border, not text
        ink = mask[y:y + bh, x:x + bw]
        density = float((ink > 0).mean())
        if density < 0.04:
            continue
        crisp_share = float((ink > 0).sum()) / max(1.0, float(hot[y:y + bh, x:x + bw].sum()))
        if crisp_share < 0.3:
            continue  # mostly a smooth band (film subtitles), not identical overlay text
        score = float(freq[y:y + bh, x:x + bw][ink > 0].mean())
        boxes.append([x, y, bw, bh, score])
    # pad (text glow / anti-aliasing) and merge overlaps
    padx, pady = int(w * 0.012) + 2, int(h * 0.018) + 2
    rects = []
    for x, y, bw, bh, sc in boxes:
        rects.append([max(0, x - padx), max(0, y - pady), min(w, x + bw + padx), min(h, y + bh + pady), sc])
    merged = True
    while merged:
        merged = False
        for i in range(len(rects)):
            for j in range(i + 1, len(rects)):
                a, b = rects[i], rects[j]
                if a[0] <= b[2] and b[0] <= a[2] and a[1] <= b[3] and b[1] <= a[3]:
                    rects[i] = [min(a[0], b[0]), min(a[1], b[1]), max(a[2], b[2]), max(a[3], b[3]), max(a[4], b[4])]
                    rects.pop(j)
                    merged = True
                    break
            if merged:
                break
    return [[round(r[0] / w, 4), round(r[1] / h, 4), round((r[2] - r[0]) / w, 4), round((r[3] - r[1]) / h, 4), round(r[4], 3)] for r in rects]


def debug_image(freq, boxes, path):
    h, w = freq.shape
    heat = cv2.applyColorMap(np.clip(freq * 255, 0, 255).astype(np.uint8), cv2.COLORMAP_INFERNO)
    for x, y, bw, bh, sc in boxes:
        p1 = (int(x * w), int(y * h))
        p2 = (int((x + bw) * w), int((y + bh) * h))
        cv2.rectangle(heat, p1, p2, (80, 255, 80), 2)
        cv2.putText(heat, f"{sc:.2f}", (p1[0], max(12, p1[1] - 4)), cv2.FONT_HERSHEY_SIMPLEX, 0.45, (80, 255, 80), 1)
    cv2.imwrite(path, heat)


# ----------------------------------------------------------------------------- main
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--json", default="assets/clips/picture_words.json")
    ap.add_argument("--out", default="assets/clips/watermark_mask.json")
    ap.add_argument("--debug", default="build/watermark_debug")
    ap.add_argument("--sample", type=int, default=40, help="clips per set")
    ap.add_argument("--threshold", type=float, default=0.42, help="share of clips that must show the text")
    ap.add_argument("--local", help="folder with already downloaded .mp4 files (set = sub-folder name)")
    ap.add_argument("--keep-existing", action="store_true", help="do not overwrite the output when nothing is found")
    a = ap.parse_args()

    os.makedirs(a.debug, exist_ok=True)
    groups = {}  # (set, w, h) -> list of maps

    jobs = []
    if a.local:
        for root, _, files in os.walk(a.local):
            sid = os.path.basename(root) or "*"
            for f in sorted(files):
                if f.lower().endswith((".mp4", ".mkv", ".mov", ".webm")):
                    jobs.append((sid, os.path.join(root, f), None))
    else:
        clips = load_clips(a.json)
        by_set = {}
        for sid, url in clips:
            by_set.setdefault(sid, []).append(url)
        rnd = random.Random(1405)
        tmp = os.path.join(tempfile.gettempdir(), "shavix_clips")
        os.makedirs(tmp, exist_ok=True)
        for sid, urls in by_set.items():
            pick = rnd.sample(urls, min(a.sample, len(urls)))
            log(f"set {sid}: downloading {len(pick)} of {len(urls)} clips")
            with cf.ThreadPoolExecutor(8) as ex:
                for p in ex.map(lambda u: download(u, tmp), pick):
                    if p:
                        jobs.append((sid, p, None))

    log(f"analysing {len(jobs)} clips ...")
    if not jobs:
        log("::warning::no clip could be downloaded - the media server may block this network. "
            "Use the in-app mask editor (wand icon above the player).")
    for sid, path, _ in jobs:
        r = clip_features(path)
        if r is None:
            continue
        m, (sw, sh) = r
        groups.setdefault((sid, sw, sh), []).append(m)

    # one extra group per resolution over all sets (catches the same overlay everywhere)
    by_res = {}
    for (sid, sw, sh), maps in groups.items():
        by_res.setdefault((sw, sh), []).extend(maps)

    rules = []
    found = 0

    def run(sid, sw, sh, maps):
        nonlocal found
        if len(maps) < 4:
            return
        freq = np.mean(np.stack(maps), axis=0)
        bx = boxes_from_frequency(freq, a.threshold)
        debug_image(freq, bx, os.path.join(a.debug, f"{sid.replace('*', 'all')}_{sw}x{sh}.png"))
        log(f"  {sid:6s} {sw}x{sh}  clips={len(maps):3d}  boxes={bx}")
        if bx:
            found += len(bx)
            rules.append({"set": sid, "aspect": round(sw / sh, 4), "res": f"{sw}x{sh}", "clips": len(maps), "boxes": [b[:4] for b in bx], "scores": [b[4] for b in bx]})

    for (sid, sw, sh), maps in sorted(groups.items()):
        run(sid, sw, sh, maps)
    for (sw, sh), maps in sorted(by_res.items()):
        if len({k[0] for k in groups if k[1] == sw and k[2] == sh}) > 1:
            run("*", sw, sh, maps)

    if found == 0 and a.keep_existing and os.path.exists(a.out):
        log("no overlay text found - keeping the existing", a.out)
        return 0
    out = {
        "version": 2,
        "updated": int(dt.datetime.now(dt.timezone.utc).timestamp() * 1000) if rules else 0,
        "generated": dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "method": "auto",
        "style": "auto",
        "blur": 16,
        "downloaded": len(jobs),
        "rules": rules,
        "clips": {},
    }
    os.makedirs(os.path.dirname(a.out) or ".", exist_ok=True)
    json.dump(out, open(a.out, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    log(f"wrote {a.out}: {len(rules)} rules, {found} boxes")
    return 0


if __name__ == "__main__":
    sys.exit(main())
