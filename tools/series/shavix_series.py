#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Shavix – «آموزش با سریال» toolkit
=================================

Three commands that produce exactly the files the app section expects.

1) cut    – an episode (video + English subtitle [+ Persian subtitle]) -> N clips
            (~1 minute, cut in silences between lines) with mp4, thumbnail,
            en/fa/bilingual SRT + VTT and a clip_XX.json skeleton whose
            transcript is already filled (English + aligned Persian line).

     python shavix_series.py cut --video ep.mkv --en ep_en.srt [--fa ep_fa.srt | --fa-from-video]
            --out out/my-show-s01e01 --clips 20 [--sync-en-to-fa] [--end 1263]

2) check  – validates every clip_XX.json (structure, counts, line ids, times,
            cloze answers, ordering letters …) and prints a report.

     python shavix_series.py check out/my-show-s01e01

3) pack   – builds the server files: all_clips.json, index.json and the
            catalog.json entry (merged into an existing catalog).

     python shavix_series.py pack out/my-show-s01e01
            --id my-show-s01 --title-en "My Show" --title-fa "سریال من" --season 1
            --base-url https://media.shavix.xyz/series/my-show/season-1
            --episode-label "فصل ۱ • قسمت ۱" --level "B1–B2" --catalog catalog.json

Upload the folder to <base-url> on the media host and catalog.json to
https://media.shavix.xyz/series/catalog.json — the app picks the new series up
automatically (no new app version needed). See SERIES_GUIDE_FA.md.

Needs: Python 3.9+, ffmpeg (or `pip install imageio-ffmpeg`), numpy (cut only).
"""
import argparse
import json
import math
import os
import re
import shutil
import subprocess
import sys

RLE = "\u202b"
LEVELS = {"A1", "A2", "A2–B1", "B1", "B1+", "B2", "C1", "C2"}


# ----------------------------------------------------------------- helpers

def ffmpeg_bin():
    exe = shutil.which("ffmpeg")
    if exe:
        return exe
    try:
        import imageio_ffmpeg  # type: ignore
        return imageio_ffmpeg.get_ffmpeg_exe()
    except Exception:
        sys.exit("ffmpeg not found: install ffmpeg or `pip install imageio-ffmpeg`")


def ts(t, sep=","):
    t = max(0.0, t)
    ms = int(round(t * 1000))
    h, ms = divmod(ms, 3600000)
    m, ms = divmod(ms, 60000)
    s, ms = divmod(ms, 1000)
    return f"{h:02d}:{m:02d}:{s:02d}{sep}{ms:03d}"


def parse_srt(path):
    raw = open(path, "rb").read()
    for enc in ("utf-8-sig", "utf-16", "cp1256", "latin-1"):
        try:
            text = raw.decode(enc)
            break
        except UnicodeDecodeError:
            continue
    text = text.replace("\r", "")
    out = []
    for block in re.split(r"\n\s*\n", text.strip()):
        lines = block.split("\n")
        for i, l in enumerate(lines):
            m = re.match(r"(\d+):(\d+):(\d+)[,.](\d+)\s*-->\s*(\d+):(\d+):(\d+)[,.](\d+)", l)
            if m:
                g = list(map(int, m.groups()))
                s = g[0] * 3600 + g[1] * 60 + g[2] + g[3] / 1000
                e = g[4] * 3600 + g[5] * 60 + g[6] + g[7] / 1000
                body = "\n".join(lines[i + 1:]).strip()
                body = re.sub(r"<[^>]+>", "", body)
                body = re.sub(r"\{[^}]*\}", "", body)
                if body:
                    out.append({"s": s, "e": e, "t": body})
                break
    return out


AD_WORDS = ("www.", ".com", ".in", "http", "subtitle", "sync", "corrected by", "translated", "مترجم", "ترجمه و", "زیرنویس", "دانلود", "instagram", "telegram")


def is_ad(t):
    low = t.lower()
    return any(w in low for w in AD_WORDS)


def one_line(t):
    return " ".join(t.split())


def write_srt(path, cues, rtl=False):
    with open(path, "w", encoding="utf-8-sig" if rtl else "utf-8") as f:
        for k, (s, e, t) in enumerate(cues, 1):
            if rtl:
                t = "\n".join(RLE + l for l in t.split("\n"))
            f.write(f"{k}\n{ts(s)} --> {ts(e)}\n{t}\n\n")


def write_vtt(path, cues, rtl=False):
    with open(path, "w", encoding="utf-8") as f:
        f.write("WEBVTT\n\n")
        for k, (s, e, t) in enumerate(cues, 1):
            if rtl:
                t = "\n".join(RLE + l for l in t.split("\n"))
            f.write(f"{k}\n{ts(s, '.')} --> {ts(e, '.')}\n{t}\n\n")


def sensitivity_of(w):
    w = (w or "").strip()
    if w.startswith("ندارد"):
        return 0
    if w.startswith("کم"):
        return 1
    if w.startswith("متوسط"):
        return 2
    if w.startswith("بالا"):
        return 3
    return 1


# ----------------------------------------------------------------- cut

def sync_en_to_fa(en, fa):
    """Shift each English cue so that it matches the Persian subtitle timing
    (useful when the English file comes from another release, e.g. HDTV vs BluRay)."""
    import numpy as np
    if not fa:
        return en
    ps = np.array([c["s"] for c in fa])
    es = np.array([c["s"] for c in en])
    offs = np.arange(-4, 4.001, 0.02)
    res = []
    for s in es:
        idx = np.where(abs(es - s) < 35)[0]
        sc = []
        for o in offs:
            d = np.min(abs(ps[None, :] - (es[idx, None] + o)), axis=1)
            sc.append((d < 0.12).sum())
        sc = np.array(sc)
        res.append(offs[sc == sc.max()].mean())
    sm = [float(np.median(res[max(0, i - 4): i + 5])) for i in range(len(res))]
    out = [{"s": c["s"] + o, "e": c["e"] + o, "t": c["t"]} for c, o in zip(en, sm)]
    for a, b in zip(out, out[1:]):
        if a["e"] > b["s"] - 0.02:
            a["e"] = b["s"] - 0.02
    return out


def choose_cuts(cues, n, end):
    iv = sorted((c["s"], c["e"]) for c in cues)
    merged = []
    for s, e in iv:
        if merged and s <= merged[-1][1] + 0.05:
            merged[-1][1] = max(merged[-1][1], e)
        else:
            merged.append([s, e])
    gaps = [(merged[i][1], merged[i + 1][0]) for i in range(len(merged) - 1) if merged[i + 1][0] - merged[i][1] > 0.15]
    cuts = [0.0]
    for k in range(1, n):
        t = k * end / n
        cand = [g for g in gaps if abs((g[0] + g[1]) / 2 - t) < 16 and (g[0] + g[1]) / 2 > cuts[-1] + 30]
        if not cand:
            cuts.append(round(t, 2))
            continue
        g = max(cand, key=lambda g: (g[1] - g[0]) - 0.15 * abs((g[0] + g[1]) / 2 - t))
        cuts.append(round(min(g[0] + 0.35, (g[0] + g[1]) / 2), 2))
    cuts.append(round(end, 2))
    return cuts


def align_fa(en_cue, fa_cues):
    """Persian text of the cues that overlap an English cue the most."""
    best = []
    for f in fa_cues:
        ov = min(en_cue["e"], f["e"]) - max(en_cue["s"], f["s"])
        if ov > 0.25 * min(en_cue["e"] - en_cue["s"], f["e"] - f["s"]):
            best.append(f["t"])
    return one_line(" ".join(best))


def cmd_cut(a):
    ff = ffmpeg_bin()
    os.makedirs(a.out, exist_ok=True)
    en = [c for c in parse_srt(a.en) if not is_ad(c["t"])]
    fa = []
    if a.fa:
        fa = [c for c in parse_srt(a.fa) if not is_ad(c["t"])]
    elif a.fa_from_video:
        tmp = os.path.join(a.out, "_fa_from_video.srt")
        subprocess.run([ff, "-nostdin", "-hide_banner", "-loglevel", "error", "-y", "-i", a.video, "-map", f"0:s:{a.fa_stream}", tmp], check=True, stdin=subprocess.DEVNULL)
        fa = [c for c in parse_srt(tmp) if not is_ad(c["t"])]
    if a.sync_en_to_fa and fa:
        en = sync_en_to_fa(en, fa)
    end = a.end or max(c["e"] for c in en) + 1.5
    cuts = choose_cuts(en + fa, a.clips, end)
    print("cuts:", cuts)
    for k in range(a.clips):
        if a.limit and k >= a.limit:
            break
        s0, s1 = cuts[k], cuts[k + 1]
        dur = round(s1 - s0, 3)
        cid = f"clip_{k + 1:02d}"
        d = os.path.join(a.out, cid)
        os.makedirs(d, exist_ok=True)
        mp4 = os.path.join(d, f"{cid}.mp4")
        subprocess.run([ff, "-nostdin", "-hide_banner", "-loglevel", "error", "-y", "-ss", str(s0), "-i", a.video, "-t", str(dur),
                        "-map", "0:v:0", "-map", "0:a:0", "-vf", "scale=854:480,setsar=1", "-c:v", "libx264", "-preset", "medium", "-crf", "22",
                        "-pix_fmt", "yuv420p", "-af", f"afade=t=in:d=0.15,afade=t=out:st={max(0, dur - 0.25):.3f}:d=0.25",
                        "-c:a", "aac", "-b:a", "128k", "-ac", "2", "-movflags", "+faststart", "-map_metadata", "-1", "-sn", mp4], check=True, stdin=subprocess.DEVNULL)
        mid = s0 + dur / 2
        subprocess.run([ff, "-nostdin", "-hide_banner", "-loglevel", "error", "-y", "-ss", str(dur / 2), "-i", mp4, "-frames:v", "1", "-q:v", "3",
                        os.path.join(d, f"{cid}_thumbnail.jpg")], check=True, stdin=subprocess.DEVNULL)
        rel = lambda t: round(min(max(t - s0, 0), dur), 3)
        lines = []
        for i, c in enumerate(en):
            m = (c["s"] + c["e"]) / 2
            if not (s0 <= m < s1):
                continue
            t = one_line(c["t"])
            typ = "sound" if (t.startswith("(") and t.endswith(")")) or (t.startswith("[") and t.endswith("]")) else ("song" if "♪" in t else "speech")
            lines.append({"line_id": i, "start": rel(c["s"]), "end": rel(c["e"]), "en": t, "en_display": c["t"], "fa": align_fa(c, fa), "type": typ})
        fa_lines = [{"start": rel(c["s"]), "end": rel(c["e"]), "fa": c["t"]} for c in fa if s0 <= (c["s"] + c["e"]) / 2 < s1]
        write_srt(os.path.join(d, f"{cid}_en.srt"), [(x["start"], x["end"], x["en_display"]) for x in lines])
        write_vtt(os.path.join(d, f"{cid}_en.vtt"), [(x["start"], x["end"], x["en_display"]) for x in lines])
        write_srt(os.path.join(d, f"{cid}_fa.srt"), [(x["start"], x["end"], x["fa"]) for x in lines if x["fa"]], rtl=True)
        write_vtt(os.path.join(d, f"{cid}_fa.vtt"), [(x["start"], x["end"], x["fa"]) for x in lines if x["fa"]], rtl=True)
        write_srt(os.path.join(d, f"{cid}_fa_original.srt"), [(x["start"], x["end"], x["fa"]) for x in fa_lines], rtl=True)
        write_srt(os.path.join(d, f"{cid}_bilingual_en_fa.srt"), [(x["start"], x["end"], x["en"] + ("\n" + RLE + x["fa"] if x["fa"] else "")) for x in lines])
        words = len(re.findall(r"[A-Za-z']+", " ".join(x["en"] for x in lines if x["type"] == "speech")))
        meta = {
            "clip_id": cid, "number": k + 1, "show": a.show or "", "season": a.season, "episode": a.episode, "episode_title": a.episode_title or "",
            "title_en": "", "title_fa": "", "cefr_level": "B1", "topics": [], "content_warning_fa": "", "sensitivity": 1, "characters": [],
            "episode_start": ts(s0), "episode_end": ts(s1), "start_sec": s0, "end_sec": s1, "duration_sec": dur,
            "speech_lines": sum(1 for x in lines if x["type"] == "speech"), "word_count": words, "words_per_minute": round(words / (dur / 60)) if dur else 0,
            "files": {"video": f"{cid}.mp4", "thumbnail": f"{cid}_thumbnail.jpg", "sub_en_srt": f"{cid}_en.srt", "sub_fa_srt": f"{cid}_fa.srt",
                      "sub_fa_original_srt": f"{cid}_fa_original.srt", "sub_bilingual_srt": f"{cid}_bilingual_en_fa.srt",
                      "sub_en_vtt": f"{cid}_en.vtt", "sub_fa_vtt": f"{cid}_fa.vtt"},
            "scene_fa": "", "summary_fa": "", "transcript": lines, "fa_original_subtitle": fa_lines,
            "vocabulary": [], "expressions": [], "grammar": [], "culture_notes_fa": [],
            "exam": {"comprehension_mcq": [], "vocabulary_mcq": [], "listening_cloze": [], "true_false": [],
                     "ordering": {"instruction_en": "Put the sentences in the order you hear them.",
                                  "instruction_fa": "جمله‌ها را به ترتیبی که در کلیپ می‌شنوید مرتب کنید.", "items": [], "answer": ""},
                     "dictation": [], "speaking": {"fa": "", "en": ""}, "writing": {"fa": "", "en": ""}},
            "_todo": "Fill titles, level, warning, scene, summary, vocabulary, expressions, grammar, culture and exam (see SERIES_GUIDE_FA.md / PROMPT).",
        }
        json.dump(meta, open(os.path.join(d, f"{cid}.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=2)
        print(f"{cid}: {ts(s0)} – {ts(s1)} ({dur:.1f}s, {len(lines)} lines)")
    print("done ->", a.out)


# ----------------------------------------------------------------- check

def find_clips(folder):
    out = []
    base = folder
    if os.path.isdir(os.path.join(folder, "clips")):
        base = os.path.join(folder, "clips")
    for name in sorted(os.listdir(base)):
        d = os.path.join(base, name)
        j = os.path.join(d, f"{name}.json")
        if os.path.isdir(d) and os.path.exists(j):
            out.append((name, d, j))
    return base, out


def check_clip(j, d):
    errs, warns = [], []
    def need(cond, msg, warn=False):
        if not cond:
            (warns if warn else errs).append(msg)
    for k in ("clip_id", "number", "title_en", "title_fa", "cefr_level", "duration_sec", "transcript", "vocabulary", "exam", "files"):
        need(k in j, f"missing field: {k}")
    if errs:
        return errs, warns
    need(bool(j["title_en"]) and bool(j["title_fa"]), "title_en / title_fa empty")
    need(j["cefr_level"] in LEVELS, f"cefr_level unusual: {j['cefr_level']}", warn=True)
    need(bool(j.get("content_warning_fa")), "content_warning_fa empty", warn=True)
    need(bool(j.get("scene_fa")) and bool(j.get("summary_fa")), "scene_fa / summary_fa empty")
    dur = float(j["duration_sec"])
    tr = j["transcript"]
    ids = {x["line_id"]: x for x in tr}
    need(len(tr) > 0, "transcript empty")
    for x in tr:
        need(0 <= x["start"] <= x["end"] <= dur + 0.05, f"line {x['line_id']} time out of clip")
        need(x.get("type") in ("speech", "sound", "song"), f"line {x['line_id']} bad type")
        if x.get("type") == "speech":
            need(bool(x.get("fa")), f"line {x['line_id']} has no Persian translation", warn=True)
    for f in j["files"].values():
        need(os.path.exists(os.path.join(d, f)), f"file missing: {f}")
    voc = j["vocabulary"]
    need(len(voc) >= 6, f"vocabulary: {len(voc)} (6–10 expected)", warn=len(voc) > 0)
    for v in voc:
        for k in ("w", "pos", "ipa", "fa", "en", "ex"):
            need(bool(v.get(k)), f"vocab '{v.get('w')}' missing {k}", warn=(k in ("ipa", "en")))
        if v.get("line_id") is not None:
            need(v["line_id"] in ids, f"vocab '{v.get('w')}' line_id {v['line_id']} not in transcript")
    need(len(j.get("expressions", [])) >= 2, "expressions < 2", warn=True)
    need(len(j.get("grammar", [])) >= 1, "grammar empty", warn=True)
    ex = j["exam"]
    for q in ex.get("comprehension_mcq", []) + ex.get("vocabulary_mcq", []):
        need(len(q.get("options", [])) == 4, f"MCQ needs 4 options: {q.get('q_en') or q.get('q')}")
        need(0 <= int(q.get("answer", -1)) < len(q.get("options", [])), f"MCQ answer index wrong: {q.get('q_en') or q.get('q')}")
    need(len(ex.get("comprehension_mcq", [])) >= 3, "comprehension_mcq < 3", warn=True)
    for z in ex.get("listening_cloze", []):
        line = ids.get(z.get("line_id"))
        need(line is not None, f"cloze line_id {z.get('line_id')} not in transcript")
        if line:
            need(re.search(r"\b" + re.escape(z.get("answer", "")) + r"\b", line["en"]) is not None, f"cloze answer '{z.get('answer')}' not in line {z['line_id']}")
            need("_____" in z.get("sentence", ""), f"cloze sentence has no blank (line {z['line_id']})")
            need(abs(z.get("start", -1) - line["start"]) < 0.01 and abs(z.get("end", -1) - line["end"]) < 0.01, f"cloze times differ from line {z['line_id']}", warn=True)
    for t in ex.get("true_false", []):
        need(isinstance(t.get("answer"), bool), f"true_false answer must be true/false: {t.get('s')}")
    o = ex.get("ordering") or {}
    if o.get("items"):
        labels = [i["label"] for i in o["items"]]
        need(sorted(o.get("answer", "")) == sorted(labels), "ordering answer letters do not match items")
        texts = {x["en"] for x in tr}
        for i in o["items"]:
            need(i["en"] in texts, f"ordering item not a transcript line: {i['en'][:40]}", warn=True)
    for z in ex.get("dictation", []):
        line = ids.get(z.get("line_id"))
        need(line is not None and line["en"] == z.get("answer"), f"dictation answer must equal transcript line {z.get('line_id')}")
    need(bool((ex.get("speaking") or {}).get("fa")), "speaking prompt empty", warn=True)
    need(bool((ex.get("writing") or {}).get("fa")), "writing prompt empty", warn=True)
    return errs, warns


def cmd_check(a):
    base, clips = find_clips(a.folder)
    if not clips:
        sys.exit(f"no clip_XX/clip_XX.json found in {a.folder}")
    total_e = 0
    for name, d, jp in clips:
        j = json.load(open(jp, encoding="utf-8"))
        e, w = check_clip(j, d)
        total_e += len(e)
        flag = "OK " if not e else "ERR"
        print(f"[{flag}] {name}: {len(j.get('transcript', []))} lines, {len(j.get('vocabulary', []))} words, {len(e)} errors, {len(w)} warnings")
        for x in e:
            print("      ✗", x)
        for x in w:
            print("      ·", x)
    print("\nRESULT:", "all clips valid ✅" if total_e == 0 else f"{total_e} errors ❌")
    return total_e


# ----------------------------------------------------------------- pack

def cmd_pack(a):
    base, clips = find_clips(a.folder)
    if not clips:
        sys.exit(f"no clips in {a.folder}")
    if not a.skip_check and cmd_check(a) > 0 and not a.force:
        sys.exit("fix the errors first (or use --force)")
    url = a.base_url.rstrip("/")
    all_clips, index_clips = [], []
    for name, d, jp in clips:
        j = json.load(open(jp, encoding="utf-8"))
        j.pop("_todo", None)
        if "sensitivity" not in j or j.get("sensitivity") is None:
            j["sensitivity"] = sensitivity_of(j.get("content_warning_fa", ""))
        json.dump(j, open(jp, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
        slim = dict(j)
        slim.pop("fa_original_subtitle", None)
        all_clips.append(slim)

        def entry(fn):
            p = os.path.join(d, fn)
            return {"name": fn, "url": f"{url}/{name}/{fn}", "size": os.path.getsize(p) if os.path.exists(p) else 0}

        f = j["files"]
        index_clips.append({
            "id": name, "folder": name,
            "video": entry(f["video"]), "thumbnail": entry(f["thumbnail"]), "meta": entry(f"{name}.json"),
            "subtitles": {
                "bilingual_en_fa_srt": entry(f.get("sub_bilingual_srt", f"{name}_bilingual_en_fa.srt")),
                "en_srt": entry(f.get("sub_en_srt", f"{name}_en.srt")), "en_vtt": entry(f.get("sub_en_vtt", f"{name}_en.vtt")),
                "fa_srt": entry(f.get("sub_fa_srt", f"{name}_fa.srt")), "fa_vtt": entry(f.get("sub_fa_vtt", f"{name}_fa.vtt")),
                "fa_original_srt": entry(f.get("sub_fa_original_srt", f"{name}_fa_original.srt")),
            },
            "other": {},
        })
    out_root = a.folder
    data_dir = os.path.join(out_root, "data")
    os.makedirs(data_dir, exist_ok=True)
    json.dump({"schema": "shavix-series-1", "source": a.title_en, "clips": all_clips},
              open(os.path.join(data_dir, "all_clips.json"), "w", encoding="utf-8"), ensure_ascii=False, separators=(",", ":"))
    path = url.split("/series/", 1)[-1] if "/series/" in url else ""
    index = {"path": f"series/{path}" if path else "", "base_url": url, "clip_count": len(index_clips), "clips": index_clips,
             "other_files": [{"folder": "data", "name": "all_clips.json", "url": f"{url}/data/all_clips.json",
                              "size": os.path.getsize(os.path.join(data_dir, "all_clips.json"))}]}
    json.dump(index, open(os.path.join(out_root, "index.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    # catalog entry
    cat_path = a.catalog
    cat = {"schema": "shavix-series-catalog-1", "series": []}
    if cat_path and os.path.exists(cat_path):
        cat = json.load(open(cat_path, encoding="utf-8"))
    poster = a.poster or index_clips[min(2, len(index_clips) - 1)]["thumbnail"]["url"]
    entry = {
        "id": a.id, "title_en": a.title_en, "title_fa": a.title_fa, "season": a.season,
        "episode_label": a.episode_label or f"فصل {a.season}", "description_fa": a.description_fa or "",
        "level": a.level, "accent": a.accent, "genre_fa": a.genre_fa or "", "color": a.color, "color2": a.color2,
        "index": f"{url}/index.json", "data": f"{url}/data/all_clips.json", "poster": poster,
    }
    cat["series"] = [s for s in cat.get("series", []) if s.get("id") != a.id] + [entry]
    from datetime import date
    cat["updated"] = date.today().isoformat()
    target = cat_path or os.path.join(out_root, "catalog.json")
    json.dump(cat, open(target, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    print(f"✅ {len(index_clips)} clips\n   {os.path.join(out_root, 'index.json')}\n   {os.path.join(data_dir, 'all_clips.json')}\n   catalog -> {target}")
    print(f"\nUpload the folder to {url}/  (clip_XX/, data/, index.json)\nand catalog.json to https://media.shavix.xyz/series/catalog.json")


def main():
    p = argparse.ArgumentParser(description="Shavix series toolkit")
    sub = p.add_subparsers(dest="cmd", required=True)
    c = sub.add_parser("cut", help="cut an episode into clips with subtitles and json skeletons")
    c.add_argument("--video", required=True)
    c.add_argument("--en", required=True, help="English .srt")
    c.add_argument("--fa", help="Persian .srt")
    c.add_argument("--fa-from-video", action="store_true", help="extract the Persian subtitle track from the video")
    c.add_argument("--fa-stream", type=int, default=0, help="subtitle stream index for --fa-from-video")
    c.add_argument("--sync-en-to-fa", action="store_true", help="re-time English cues to the Persian subtitle (different releases)")
    c.add_argument("--out", required=True)
    c.add_argument("--clips", type=int, default=20)
    c.add_argument("--end", type=float, default=0, help="last second to use (skip end credits)")
    c.add_argument("--limit", type=int, default=0, help="only produce the first N clips (test)")
    c.add_argument("--show", default="")
    c.add_argument("--season", type=int, default=1)
    c.add_argument("--episode", type=int, default=1)
    c.add_argument("--episode-title", default="")
    c.set_defaults(fn=cmd_cut)
    k = sub.add_parser("check", help="validate clip json files")
    k.add_argument("folder")
    k.set_defaults(fn=cmd_check)
    q = sub.add_parser("pack", help="build index.json, all_clips.json and the catalog entry")
    q.add_argument("folder")
    q.add_argument("--id", required=True)
    q.add_argument("--title-en", required=True)
    q.add_argument("--title-fa", required=True)
    q.add_argument("--season", type=int, default=1)
    q.add_argument("--base-url", required=True)
    q.add_argument("--episode-label", default="")
    q.add_argument("--description-fa", default="")
    q.add_argument("--level", default="B1–B2")
    q.add_argument("--accent", default="American")
    q.add_argument("--genre-fa", default="")
    q.add_argument("--color", default="#B8283B")
    q.add_argument("--color2", default="#1B2A4A")
    q.add_argument("--poster", default="")
    q.add_argument("--catalog", default="", help="existing catalog.json to merge into")
    q.add_argument("--skip-check", action="store_true")
    q.add_argument("--force", action="store_true")
    q.set_defaults(fn=cmd_pack)
    a = p.parse_args()
    r = a.fn(a)
    if a.cmd == "check" and r:
        sys.exit(1)


if __name__ == "__main__":
    main()
