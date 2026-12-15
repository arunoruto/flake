"""The fit has to recover stepped offsets and framerate drift despite the wrong
pairs an LLM makes."""

from llm_subsync import fit, seg_at

times = range(30, 2400, 7)


def wrong_every_fifth(truth):
    # Confident but wrong matches, minutes away.
    return [(x, y + 300 if i % 5 == 0 else y) for i, (x, y) in enumerate(truth)]


# A release with two seconds cut at three scene breaks.
step = lambda t: -2 - 2 * (t > 600) - 2 * (t > 1200) - 2 * (t > 1800)  # noqa: E731
segs, inliers = fit(wrong_every_fifth([(t, t + step(t)) for t in times]))
assert len(segs) == 4, segs
for t in (100, 700, 1300, 2000):
    scale, offset = seg_at(segs, t)
    assert scale == 1.0 and abs(offset - step(t)) < 0.01, (t, scale, offset)
assert inliers == len(times) - len(times[::5]), inliers

# 23.976 -> 25 fps drift plus an offset: one segment, the right scale.
segs, _ = fit(wrong_every_fifth([(t, t * 25 / 23.976 + 1.2) for t in times]))
assert len(segs) == 1 and abs(segs[0][1] - 25 / 23.976) < 1e-9, segs
assert abs(segs[0][2] - 1.2) < 0.01, segs
print("ok")
