"""Offline directory, report and randomized invariant tests. Standard library only."""
from collections import Counter
from pathlib import Path
import json
import random
import subprocess
import sys
import tempfile

from verify_cli import ROOT, HEADER, png


FLAGS = ("--classes", "0,1,2", "--ignore", "255")
CLI = ROOT / "_build/js" / ("release" if "--release" in sys.argv else "debug") / "build/cmd/main/main.js"


def run(code, *args):
    proc = subprocess.run(["node", CLI, *args], capture_output=True, timeout=45)
    assert proc.returncode == code, (args, proc.returncode, proc.stderr[:300])
    if code == 2:
        assert not proc.stdout
        return proc.stderr.decode()
    assert not proc.stderr
    return proc.stdout.decode("utf-8")


def check_delivery():
    demo = ROOT / "examples/delivery"
    args = ("scan", demo / "images", demo / "masks", "--mask-suffix", "_mask", *FLAGS)
    result = run(1, *args)
    assert run(1, *args) == result
    report = json.loads(result)
    stats = report["summary"]
    assert stats["samples"] == 4 and stats["decoded"] == 2
    assert stats["needs_review"] == 3 and stats["review_fraction"] == .75
    assert [item["pixels"] for item in stats["classes"]] == [5, 3, 0]
    assert [item["samples"] for item in stats["classes"]] == [2, 2, 0]
    assert stats["pixels"] == 10 and stats["ignored_pixels"] == stats["unknown_pixels"] == 1
    assert stats["issues"] == dict(SIZE_MISMATCH=1, UNKNOWN_LABEL=1, MISSING_MASK=1, ORPHAN_MASK=1)
    html = run(1, *args, "--format", "html")
    assert html.count("<tr class=review>") == 3 and html.count("<tr class=pass>") == 1
    assert "75.00%" in html and "default-src 'none'" in html
    assert run(1, *args, "--format", "html") == html
    assert "MISSING_MASK" in run(2, "manifest", *args[1:5])


def check_paths(tmp):
    images, masks = tmp / "images", tmp / "masks"
    for root in (images, masks):
        (root / "nested").mkdir(parents=True)
    assert "OVERLAPPING_ROOTS" in run(2, "scan", tmp, masks, *FLAGS)
    assert "EMPTY_DATASET" in run(2, "scan", images, masks, *FLAGS)
    for index, name in enumerate(["A", "nested/A", "巡检 & 01"]):
        (images / (name + ".PNG")).write_bytes(png(2, 1, [index, 0]))
        (masks / (name + "_mask.PNG")).write_bytes(png(2, 1, [1, 0]))
    pair = (images, masks, "--mask-suffix", "_mask")
    manifest = masks / "manifest.tsv"
    text = run(0, "manifest", *pair)
    assert text.startswith(HEADER) and text.count("\n") == 4
    manifest.write_bytes(text.encode())
    report = json.loads(run(0, "scan", *pair, *FLAGS))
    assert report["summary"]["repeated_masks"] == 2
    assert report["summary"]["repeated_images"] == 0
    assert run(0, "repairs", manifest, *FLAGS).count("\n") == 1
    by_list = json.loads(run(0, "summary", manifest, *FLAGS))
    assert [r["mask"] for r in by_list["results"]] == [r["mask"] for r in report["results"]]
    (images / "copy.png").write_bytes((images / "A.PNG").read_bytes())
    (masks / "copy.png").write_bytes(png(2, 1, [0, 1]))
    (images / "nested/A.jpg").write_bytes(b"ambiguous")
    (masks / "nested/A.png").write_bytes(png(1, 1, [0]))
    broken = bytearray(png(1, 1, [1]))
    broken[19] ^= 1
    (images / "broken.png").write_bytes(broken)
    (masks / "broken.png").write_bytes(png(1, 1, [0]))
    rows = json.loads(run(1, "scan", *pair, *FLAGS))["results"]
    lookup = {r["sample_id"]: r for r in rows}
    assert lookup["copy"]["duplicate_image_of"] == "A", lookup["copy"]
    assert lookup["copy"]["mask"]["issues"] == ["REPEATED_IMAGE"]
    assert lookup["nested/A"]["mask"]["issues"] == ["DUPLICATE_IMAGE", "DUPLICATE_MASK"]
    assert lookup["broken"]["mask"]["issues"] == ["INVALID_IMAGE_HEADER"]
    assert "INVALID_IMAGE_HEADER" in run(2, "manifest", *pair)
    (masks / "unknown.jpg").write_bytes(b"unsupported")
    assert "UNSUPPORTED_IMAGE_FILE" in run(2, "scan", *pair, *FLAGS)
    manifest.write_text(HEADER + "<script>&\tcopy.png\t2\t1\n", encoding="utf-8")
    html = run(0, "html", manifest, *FLAGS)
    assert "<script>" not in html and "&lt;script&gt;&amp;" in html


def properties(tmp):
    # Every seed is reproducible. Reordering the manifest must not change totals.
    for seed in (5, 107, 997, 8128):
        rng = random.Random(seed)
        expected, rows = {}, []
        for i in range(64):
            w, h = rng.randint(1, 53), rng.randint(1, 41)
            pixels = rng.choices([0, 1, 2, 255, rng.randrange(3, 255)], k=w*h)
            palette = rng.randbytes(768) if i % 2 else None
            data = png(w, h, pixels, palette)
            if i % 4 == 0:
                data = data[:rng.randrange(len(data))]
            else:
                expected[str(i)] = Counter(pixels)
            (tmp / f"{i}.png").write_bytes(data)
            rows.append(f"{i}\t{i}.png\t{w}\t{h}\n")
        path = tmp / "random.tsv"
        totals = sum(expected.values(), Counter())
        for order in (rows, reversed(rows)):
            path.write_bytes((HEADER + "".join(order)).encode())
            report = json.loads(run(1, "summary", path, *FLAGS))
            stats = report["summary"]
            assert stats["samples"] == 64 and stats["decoded"] == 48
            assert stats["pixels"] == sum(totals.values())
            assert stats["ignored_pixels"] == totals[255]
            assert stats["unknown_pixels"] == sum(n for k, n in totals.items() if 2 < k < 255)
            assert stats["needs_review"] == sum(r["mask"]["status"] == "REVIEW" for r in report["results"])
            for c in stats["classes"]:
                assert c["pixels"] == totals[c["label"]]
                assert c["samples"] == sum(c["label"] in v for v in expected.values())
                assert c["pixel_fraction"] == c["pixels"] / stats["pixels"]
            for record in report["results"]:
                mask = record["mask"]
                if record["sample_id"] not in expected:
                    assert mask["issues"] == ["INVALID_PNG"] and mask["width"] is None
                else:
                    valid = sum(c["pixels"] for c in mask["classes"])
                    assert valid + mask["ignored_pixels"] + mask["unknown_pixels"] == mask["width"] * mask["height"]


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("Enable assertions")
    check_delivery()
    with tempfile.TemporaryDirectory(prefix="mask-properties-") as scratch:
        check_paths(Path(scratch))
        properties(Path(scratch))
    print("Pairing, HTML, manifest round-trip and 256 randomized cases passed in both orders")
