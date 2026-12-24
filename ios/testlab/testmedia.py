#!/usr/bin/env python3
"""Writes the table of files into ios/TESTMEDIA.md from what ffprobe says
about the library: testmedia.py <lab folder> <TESTMEDIA.md>
"""
import json
import os
import re
import subprocess
import sys

LAB, DOC = sys.argv[1], sys.argv[2]
MEDIA = os.path.join(LAB, "media")
SKIP = {"jpg", "nfo", "lrc", "txt", "DS_Store"}
SIDE = {"srt", "ass", "vtt", "sub", "sup", "idx"}

# What a file is for: the first pattern that fits.
WHY = [
    (r"格式/H264 AAC 1080p24", "the plain case"), (r"格式/HEVC10 HDR10", "HDR10 with mastering data, E-AC-3"), (r"格式/MPEG2 AC3 1080i", "interlaced broadcast, MPEG-2"),
    (r"格式/AV1 10bit", "AV1 10-bit, 60 fps"), (r"格式/AV1 8bit", "AV1 8-bit"), (r"格式/VP9 Opus", "WebM"), (r"格式/VP9 10bit", "VP9 profile 2"), (r"格式/MPEG4", "AVI, MPEG-4 Part 2, 4:3"),
    (r"格式/HEVC 8bit", "MOV, PCM"), (r"格式/H264 Hi10P", "no hardware decoder on Apple devices"), (r"格式/HEVC 60p", "4K at 59.94 fps"), (r"格式/H264 PCM", "M2TS, Blu-ray LPCM"),
    (r"格式/H264 1080i50", "H.264 interlaced, MP2"), (r"格式/WMV2", "WMV, WMA"), (r"格式/H264 AAC 720p25.flv", "FLV"), (r"格式/MPEG2 PAL", "interlaced, pixels that aren't square"),
    (r"格式/ProRes", "ProRes, high bit rate"), (r"格式/VC1", "VC-1, interlaced; picture is FFmpeg's sample, no timecode"),
    (r"画面/竖屏", "portrait"), (r"画面/手机", "rotation flag"), (r"画面/21", "wider than 16:9"), (r"画面/4比3", "4:3"), (r"画面/黑边", "bars inside the picture"),
    (r"音频/TrueHD Atmos", "Atmos in TrueHD; short sample repeated, clicks at the joints"), (r"音频/EAC3 Atmos", "Atmos in E-AC-3; short sample repeated"),
    (r"音频/DTS X", "DTS:X; a fifth of a second repeated: for detection, not for listening"), (r"音频/DTS-HD", "DTS-HD MA core and extension"), (r"音频/", "each channel says its name"),
    (r"字幕/多音轨", "choosing tracks by language and title, forced subtitle"), (r"字幕/ASS", "ASS effects, fonts inside the file"), (r"字幕/PGS", "picture subtitles, one forced"), (r"字幕/VobSub", "DVD subtitles"),
    (r"字幕/外挂 GBK", "subtitles beside the film in GBK, Big5, UTF-8"), (r"字幕/外挂 ASS", "subtitles beside the film: ASS, SUP, VTT"), (r"字幕/外挂 VobSub", "subtitles beside the film: IDX and SUB"),
    (r"HDR/HLG", "HLG"), (r"HDR/HDR10\+", "HDR10+, another peak every two seconds"), (r"HDR/Dolby Vision P5", "no HDR10 below: wrong colours show at once"), (r"HDR/Dolby Vision P8.1", "falls back to HDR10"),
    (r"HDR/Dolby Vision P8.4", "falls back to HLG"), (r"HDR/Dolby Vision P7 MEL", "dual layer in one stream, minimal"), (r"HDR/Dolby Vision P7 FEL", "dual layer in one stream, full (neutral: looks the same without it)"),
    (r"HDR/Test Jellyfin", "made by others, no sound"),
    (r"损坏/没有索引", "MKV without Cues: seeking must still work"), (r"损坏/截断的 60", "ends at 60 %"), (r"损坏/截断的 moov", "ends at 60 %, header whole"), (r"损坏/截断的 没有", "no header: must fail with a clear error"),
    (r"损坏/数据", "about twenty damaged places in the middle"), (r"损坏/不是", "no video at all"), (r"损坏/空", "0 bytes"), (r"命名/", "names that are hard to read"),
    (r"流浪地球", "4K HDR10, TrueHD, PGS, nfo, pictures"), (r"霸王别姬", "old AVI, GBK and Big5 subtitles"), (r"千与千寻", "three languages, ASS with fonts, chapters in Japanese"), (r"Inception", "HDR10+"),
    (r"Arrival \(2016\)", "MP4 with timed text, E-AC-3; nfo, pictures"), (r"让子弹飞", "interlaced TS, two sounds"), (r"布达佩斯", "WebM, odd shape"), (r"沙丘", "AV1 21:9, Opus 7.1, chapters without names"),
    (r"卧虎藏龙", "M2TS, LPCM, SUP and ASS beside it"), (r"花样年华", "MOV, ALAC, 5:3"), (r"大闹天宫", "WMV"), (r"城南旧事", "FLV"), (r"教父 ", "45 min: long seeks, chapters, nfo"), (r"教父2", "for the collection"),
    (r"指环王", "45 min: long seeks in MP4"), (r"星际穿越", "throughput: 85 Mbit/s, 4 GB, timecode all the way"),
    (r"庆余年", "season folders, nfo, named chapters: recap, opening, credits, preview"), (r"Breaking", "named chapters: Intro, Credits; a special"), (r"Stranger", "release folders, HDR, subtitles beside it"),
    (r"海贼王", "absolute numbers, HEVC 10-bit"), (r"葬送", "chapters without names, one as long as an opening; H.264 10-bit"),
    (r"回环乐队", "album: FLAC, cover, .lrc beside"), (r"Lab Quartet", "album: ALAC, cover"), (r"单曲", "one MP3 without cover"), (r"有声书", "two hours, chapters"),
]
FATE = "FFmpeg's test suite (fate-suite.ffmpeg.org), no licence stated: tests only"


def source(p):
    if "Test Jellyfin" in p:
        return "Jellyfin test videos by Gnattu, CC BY-SA 4.0"
    if "/VC1 " in p:
        return "picture: " + FATE + "; sound: ours"
    if re.search(r"TrueHD Atmos|EAC3 Atmos|DTS X|DTS-HD", p):
        return "sound: " + FATE + "; picture: ours"
    if "P7 FEL" in p:
        return "ours; the RPU's base from " + FATE
    return "ours"


NAMES = {"h264": "H.264", "hevc": "HEVC", "mpeg2video": "MPEG-2", "av1": "AV1", "vp9": "VP9", "vc1": "VC-1", "mpeg4": "MPEG-4", "wmv2": "WMV2", "prores": "ProRes",
         "aac": "AAC", "ac3": "AC-3", "eac3": "E-AC-3", "truehd": "TrueHD", "dts": "DTS", "flac": "FLAC", "opus": "Opus", "mp3": "MP3", "mp2": "MP2", "alac": "ALAC", "wmav2": "WMA2",
         "pcm_s24le": "PCM 24", "pcm_s16le": "PCM 16", "pcm_bluray": "LPCM", "subrip": "SRT", "ass": "ASS", "hdmv_pgs_subtitle": "PGS", "dvd_subtitle": "VobSub", "mov_text": "timed text"}
CH = {1: "1.0", 2: "2.0", 6: "5.1", 8: "7.1"}


def probe(p):
    r = subprocess.run(["ffprobe", "-v", "error", "-show_streams", "-show_format", "-show_chapters", "-of", "json", p], capture_output=True, text=True)
    return json.loads(r.stdout or "{}")


def frame(p):
    r = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-read_intervals", "%+#1", "-show_entries", "frame=color_transfer:frame_side_data=side_data_type", "-of", "json", p], capture_output=True, text=True)
    return r.stdout


def row(p):
    j = probe(p)
    v, a, s = [], [], []
    hdr = ""
    for x in j.get("streams", []):
        name = NAMES.get(x.get("codec_name"), x.get("codec_name", ""))
        lang = x.get("tags", {}).get("language", "")
        lang = "" if lang == "und" else lang
        if x["codec_type"] == "video" and not x.get("disposition", {}).get("attached_pic"):
            bits = " 10-bit" if "10" in (x.get("pix_fmt") or "") else ""
            num, den = map(int, x["avg_frame_rate"].split("/"))
            fps = f"{num / den:.4g}" if den else "?"
            shape = "i" if x.get("field_order") in ("tt", "bb", "tb", "bt") else "p"
            v.append(f"{name}{bits} {x['width']}×{x['height']}{shape} {fps}")
            t = x.get("color_transfer")
            for d in x.get("side_data_list", []):
                if "dv_profile" in d:
                    n = d["dv_profile"]
                    hdr = f"Dolby Vision {n}" + (f".{d['dv_bl_signal_compatibility_id']}" if n == 8 else "") + (" FEL" if "FEL" in p else " MEL" if "MEL" in p else "")
            if not hdr and t == "arib-std-b67":
                hdr = "HLG"
            if not hdr and t == "smpte2084":
                f = frame(p)
                hdr = "HDR10+" if "2094-40" in f else "HDR10" if "Mastering" in f or "Mastering" in json.dumps(x) else "PQ"
        elif x["codec_type"] == "audio":
            prof = x.get("profile", "")
            extra = " Atmos" if "Atmos" in prof else " MA + DTS:X" if "DTS:X" in prof else "-HD MA" if "HD MA" in prof else ""
            a.append(f"{name}{extra} {CH.get(x.get('channels'), x.get('channels'))} {lang}".strip())
        elif x["codec_type"] == "subtitle":
            s.append(f"{name} {lang}".strip())
    dur = j.get("format", {}).get("duration")
    dur = f"{float(dur) / 60:.0f} min" if dur and float(dur) >= 600 else f"{float(dur):.0f} s" if dur else ""
    return "; ".join(v), hdr, ", ".join(a), s, dur, len(j.get("chapters", []))


rows, sides = [], {}
for d, dirs, files in os.walk(MEDIA):
    dirs.sort()
    rel = os.path.relpath(d, MEDIA)
    if rel.startswith(("千项", "照片")):
        continue
    if "BDMV" in dirs:
        dirs.remove("BDMV")
        n = sum(os.path.getsize(os.path.join(x, f)) for x, _, fs in os.walk(os.path.join(d, "BDMV")) for f in fs)
        uhd = "2049" in rel
        rows.append((rel + "/BDMV", "disc folder", ("HEVC 10-bit 3840×2160p + 1920×1080 layer" if uhd else "H.264 1920×1080p"), "Dolby Vision 7 FEL (layer on its own PID)" if uhd else "",
                     "AC-3 5.1 eng, AC-3 2.0 chi", "PGS chi, eng", "150 s + 70 s", f"{n / 1e6:.0f}", "ours", "two playlists, the main one of two clips with 6 chapters"))
    for f in sorted(files):
        ext = f.rsplit(".", 1)[-1]
        p = os.path.join(d, f)
        r = os.path.normpath(os.path.join(rel, f))
        if ext in SKIP or f.startswith("."):
            continue
        if ext in SIDE:
            sides.setdefault(rel, []).append(f)
            continue
        size = f"{os.path.getsize(p) / 1e6:.0f}" if os.path.getsize(p) > 1e6 else f"{os.path.getsize(p) / 1e6:.1f}"
        if ext == "iso":
            uhd = "UHD" in f
            rows.append((r, "UDF image", ("HEVC 10-bit 3840×2160p + 1920×1080 layer" if uhd else "H.264 1920×1080p"), "Dolby Vision 7 MEL (layer on its own PID)" if uhd else "",
                         "AC-3 5.1 eng, AC-3 2.0 chi", "PGS chi, eng", "150 s + 70 s", size, "ours", "disc image with two playlists"))
            continue
        v, hdr, a, s, dur, ch = row(p)
        why = next((w for k, w in WHY if re.search(k, r)), "")
        rows.append((r, ext, v, hdr, a, s, dur + (f", {ch} chapters" if ch else ""), size, source(r), why))

out = []
last = None
for r in rows:
    top = r[0].split("/")[0] + ("/" + r[0].split("/")[1] if r[0].startswith("测试/") else "")
    if top != last:
        out += ["", f"### {top}", "", "| Path | Container | Video | HDR | Audio | Subtitles | Length | MB | Source, licence | For |", "| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |"]
        last = top
    subs = r[5]
    if isinstance(subs, list):
        stem = os.path.basename(r[0]).rsplit(".", 1)[0]
        beside = [f[len(stem):].lstrip(".") for f in sides.get(os.path.dirname(r[0]), []) if f.startswith(stem)]
        subs = ", ".join(subs) + ("; " if subs and beside else "") + ("beside: " + ", ".join(beside) if beside else "")
    c = [r[0][len(top) + 1:] or r[0]] + list(r[1:5]) + [subs] + list(r[6:])
    out.append("| " + " | ".join(str(x).replace("|", "\\|") for x in c) + " |")
text = open(DOC, encoding="utf-8").read()
a, b = "<!-- table -->", "<!-- /table -->"
i, k = text.index(a) + len(a), text.index(b)
open(DOC, "w", encoding="utf-8").write(text[:i] + "\n" + "\n".join(out).strip() + "\n\n" + text[k:])
print(len(rows), "files")
