#!/usr/bin/env python3
"""Re-time an external subtitle against a subtitle track embedded in the video.

The embedded track is taken as ground truth. An LLM pairs lines that say the
same thing (across languages, too); the timing is then fitted from those pairs
in code, so the model never does arithmetic. The fit is piecewise: releases cut
a second or two at scene breaks, so a subtitle made for another release is off
by a different amount in every section. The share of external lines that land
on their section's offset is the match score; a low score means the subtitle
belongs to another episode, and the file is left alone.

Only pysubs2 and requests are needed besides the optional `anthropic` SDK, the
same libraries bazarr already ships, so the core can move into bazarr as is.
"""

import argparse
import json
import os
import statistics
import subprocess
import sys

import pysubs2

TEXT_CODECS = {"subrip", "ass", "ssa", "mov_text", "webvtt", "text"}
CHUNK = 80  # external lines per LLM request

PROMPT = """\
Below are two subtitle tracks of the same video, possibly in different \
languages. REFERENCE has correct timing; EXTERNAL does not.

For every EXTERNAL line, find the REFERENCE line that says the same thing \
(a translation or paraphrase counts). The tracks split and merge sentences \
differently: when one line covers several on the other side, pair it with \
the one where it starts. Only return pairs you are confident about, and skip \
lines that have no counterpart (song lyrics, sound descriptions, credits).

Each line is `id|text`.

REFERENCE:
{ref}

EXTERNAL:
{ext}
"""

SCHEMA = {
    "type": "object",
    "properties": {
        "pairs": {
            "type": "array",
            "items": {
                "type": "object",
                "properties": {
                    "external": {"type": "integer"},
                    "reference": {"type": "integer"},
                },
                "required": ["external", "reference"],
                "additionalProperties": False,
            },
        }
    },
    "required": ["pairs"],
    "additionalProperties": False,
}


def dialogue(subs):
    """(index, start seconds, text) for every event that carries speech."""
    out = []
    for i, ev in enumerate(subs):
        text = ev.plaintext.replace("\n", " ").replace("♪", "").strip()
        if text and not ev.is_comment:
            out.append((i, ev.start / 1000, text))
    return out


def pick_stream(video):
    """The embedded text track to trust: English without SDH, else any text."""
    probe = subprocess.run(
        ["ffprobe", "-v", "error", "-select_streams", "s", "-show_streams",
         "-of", "json", video],
        capture_output=True, check=True, text=True,
    )
    streams = [s for s in json.loads(probe.stdout)["streams"]
               if s.get("codec_name") in TEXT_CODECS]
    if not streams:
        sys.exit("no embedded text subtitle track to use as reference")

    def rank(s):
        tags = s.get("tags", {})
        title = tags.get("title", "").lower()
        return (tags.get("language") != "eng",
                "sdh" in title or s.get("disposition", {}).get("hearing_impaired", 0) == 1,
                s.get("disposition", {}).get("forced", 0) == 1)

    return min(streams, key=rank)["index"]


def extract(video, stream):
    out = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", video, "-map", f"0:{stream}", "-f", "srt", "-"],
        capture_output=True, check=True,
    )
    return pysubs2.SSAFile.from_string(out.stdout.decode("utf-8", "replace"), format_="srt")


# --- LLM -------------------------------------------------------------------


def ask_anthropic(prompt, model):
    import anthropic

    resp = anthropic.Anthropic().beta.messages.create(
        model=model,
        max_tokens=16000,
        betas=["server-side-fallback-2026-07-01"],
        fallbacks="default",
        output_config={"effort": "low", "format": {"type": "json_schema", "schema": SCHEMA}},
        messages=[{"role": "user", "content": prompt}],
    )
    if resp.stop_reason == "refusal":
        raise RuntimeError(f"model refused: {resp.stop_details}")
    if resp.stop_reason == "max_tokens":
        raise RuntimeError("answer cut off at max_tokens; lower CHUNK")
    return next(b.text for b in resp.content if b.type == "text")


def ask_openai(prompt, model, base_url):
    """Any OpenAI-compatible server: ollama, llama.cpp, vLLM, OpenRouter, ..."""
    import requests

    key = os.environ.get("LLM_SUBSYNC_API_KEY", "")
    resp = requests.post(
        base_url.rstrip("/") + "/chat/completions",
        headers={"Authorization": f"Bearer {key}"} if key else {},
        json={
            "model": model,
            "messages": [{"role": "user", "content": prompt}],
            "response_format": {
                "type": "json_schema",
                "json_schema": {"name": "pairs", "schema": SCHEMA, "strict": True},
            },
        },
        timeout=600,
    )
    resp.raise_for_status()
    return resp.json()["choices"][0]["message"]["content"]


def match(ref, ext, ask, window):
    """Pairs of (external seconds, reference seconds), one LLM call per chunk."""
    pairs = {}
    for c in range(0, len(ext), CHUNK):
        chunk = ext[c:c + CHUNK]
        lo, hi = chunk[0][1] - window, chunk[-1][1] + window
        near = [r for r in ref if lo <= r[1] <= hi]
        prompt = PROMPT.format(
            ref="\n".join(f"{i}|{t}" for i, _, t in near),
            ext="\n".join(f"{i}|{t}" for i, _, t in chunk),
        )
        ref_at = {i: s for i, s, _ in near}
        ext_at = {i: s for i, s, _ in chunk}
        for p in json.loads(ask(prompt))["pairs"]:
            # Ids the model made up, or picked from outside what it was shown.
            if p["external"] in ext_at and p["reference"] in ref_at:
                # One pair per external line; a second would double-count it.
                pairs.setdefault(p["external"], (ext_at[p["external"]], ref_at[p["reference"]]))
    return sorted(pairs.values())


# --- fit -------------------------------------------------------------------

# The only stretches subtitles really have: framerate conversions.
SCALES = sorted({1.0} | {a / b for a in (23.976, 24, 25) for b in (23.976, 24, 25)})
MIN_SEGMENT = 3  # pairs
PENALTY = 2.0  # s^2 of squared error a new segment has to save


def segments(offsets):
    """Split a run of offsets into constant pieces: [(start, end, offset)].

    Optimal partitioning on squared error: each extra piece costs PENALTY, so a
    jump has to be real (half a second over ten lines saves 2.5) to open one.
    """
    n = len(offsets)
    s1, s2 = [0.0], [0.0]
    for d in offsets:
        s1.append(s1[-1] + d)
        s2.append(s2[-1] + d * d)

    def cost(i, j):
        return s2[j] - s2[i] - (s1[j] - s1[i]) ** 2 / (j - i)

    # ponytail: O(n^2) per scale, seconds for a ~1500-line movie; PELT pruning
    # if that ever drags.
    best, cut = [0.0] + [float("inf")] * n, [0] * (n + 1)
    for j in range(MIN_SEGMENT, n + 1):
        for i in range(0, j - MIN_SEGMENT + 1):
            c = best[i] + cost(i, j) + PENALTY
            if c < best[j]:
                best[j], cut[j] = c, i
    pieces, j = [], n
    while j:
        i = cut[j]
        pieces.append((i, j, (s1[j] - s1[i]) / (j - i)))
        j = i
    return best[n], pieces[::-1]


def fit(pairs, tolerance=0.75):
    """Piecewise `ref = scale * ext + offset`: ([(from_s, scale, offset)], inliers).

    Pairs that disagree with their neighbours are wrong matches; they are set
    aside before fitting so they can't open segments of their own.
    """
    best = None
    for scale in SCALES:
        offs = [y - scale * x for x, y in pairs]
        keep = [k for k in range(len(offs))
                if abs(offs[k] - statistics.median(offs[max(0, k - 4):k + 5])) <= tolerance]
        if len(keep) < MIN_SEGMENT:
            continue
        cost, pieces = segments([offs[k] for k in keep])
        # Charge what was set aside, or a wrong scale wins by dropping pairs.
        cost += (len(offs) - len(keep)) * tolerance**2
        if best is None or cost < best[0]:
            best = (cost, scale, keep, pieces)
    if best is None:
        return [], 0
    _, scale, keep, pieces = best

    xs = [pairs[k][0] for k in keep]
    # A segment starts halfway between its first pair and the previous one's last.
    segs = [(-float("inf") if not i else (xs[i - 1] + xs[i]) / 2, scale, off)
            for i, _, off in pieces]
    inliers = sum(abs(y - (scale * x + seg_at(segs, x)[1])) <= tolerance
                  for x, y in pairs)
    return segs, inliers


def seg_at(segs, t):
    """(scale, offset) of the segment covering external time t."""
    return next((sc, off) for start, sc, off in reversed(segs) if t >= start)


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("video")
    ap.add_argument("subtitle", help="external subtitle, rewritten in place")
    ap.add_argument("--ref-stream", type=int, help="ffmpeg stream index of the reference track")
    ap.add_argument("--min-score", type=float, default=0.4,
                    help="share of external lines that must fit (default %(default)s)")
    ap.add_argument("--window", type=float, default=120,
                    help="largest offset looked for, in seconds (default %(default)s)")
    ap.add_argument("--provider", choices=["anthropic", "openai"],
                    default=os.environ.get("LLM_SUBSYNC_PROVIDER", "anthropic"))
    ap.add_argument("--model", default=os.environ.get("LLM_SUBSYNC_MODEL", "claude-opus-5-5"))
    ap.add_argument("--base-url", default=os.environ.get("LLM_SUBSYNC_BASE_URL",
                                                         "http://localhost:11434/v1"),
                    help="OpenAI-compatible endpoint, for --provider openai")
    ap.add_argument("--dry-run", action="store_true", help="report, don't write")
    args = ap.parse_args()

    stream = args.ref_stream if args.ref_stream is not None else pick_stream(args.video)
    ref = dialogue(extract(args.video, stream))
    subs = pysubs2.load(args.subtitle, encoding="utf-8-sig")
    ext = dialogue(subs)

    if args.provider == "anthropic":
        ask = lambda p: ask_anthropic(p, args.model)  # noqa: E731
    else:
        ask = lambda p: ask_openai(p, args.model, args.base_url)  # noqa: E731

    pairs = match(ref, ext, ask, args.window)
    if len(pairs) < 10:
        print(f"only {len(pairs)} matching lines: not the same video?", file=sys.stderr)
        return 2

    segs, inliers = fit(pairs)
    score = inliers / len(ext)
    print(f"reference stream {stream}: {len(pairs)} pairs, "
          f"{inliers}/{len(ext)} lines fit (score {score:.2f})")
    for start, scale, offset in segs:
        at = "start" if start < 0 else f"{int(start // 60):02d}:{start % 60:04.1f}"
        print(f"  from {at}: offset {offset:+.3f}s, scale {scale:.4f}")

    if score < args.min_score:
        print("match too weak: left unchanged", file=sys.stderr)
        return 2
    if args.dry_run:
        return 0

    for ev in subs:
        # Both ends move with the line's start, so a line never straddles a cut.
        scale, offset = seg_at(segs, ev.start / 1000)
        ev.start, ev.end = (max(0, round(scale * t + offset * 1000)) for t in (ev.start, ev.end))
    # Written in place, so the file keeps its owner and mode.
    subs.save(args.subtitle, encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
