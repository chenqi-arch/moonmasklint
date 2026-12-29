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


def directory_repairs(pair, code):
    raw = run(code, "scan", *pair, *FLAGS, "--format", "repairs")
    header, *lines = raw.splitlines()
    keys = header.split("\t")
    assert len(keys) == 15 and len(set(keys)) == 15
    return [dict(zip(keys, line.split("\t"), strict=True)) for line in lines]


def delivery_scope(tmp):
    images, masks = tmp / "photos", tmp / "labels"
    images.mkdir()
    masks.mkdir()
    pair = (images, masks)
    for name in ["a", "b"]:
        for folder in pair:
            (folder / (name + ".png")).write_bytes(png(2, 1, [1, 0]))
    path = masks / "check.tsv"
    path.write_bytes(run(0, "manifest", *pair).encode())
    direct = json.loads(run(1, "scan", *pair, *FLAGS))
    listed = json.loads(run(0, "summary", path, *FLAGS))
    assert direct["schema"] == listed["schema"] == "moonmasklint.dataset.v2"
    for kind in ["images", "masks"]:
        assert direct["summary"]["repeated_" + kind] == 1
        assert listed["summary"]["repeated_" + kind] is None
    assert listed["summary"]["duplicate_check"] == "not_checked"
    assert direct["summary"]["duplicate_check"] == "complete"
    html = run(0, "html", path, *FLAGS)
    assert "未检查" in html and "重复原图 0 张" not in html and "重复掩膜 0 张" not in html
    assert "重复原图 1 张" in run(1, "scan", *pair, *FLAGS, "--format", "html")
    assert len(run(0, "repairs", path, *FLAGS).splitlines()) == 1
    row, = directory_repairs(pair, 1)
    assert row["issues"] == "REPEATED_IMAGE" and row["duplicate_image_of"] == "a"
    assert row["duplicate_mask_of"] == "a" and row["manifest_line"] == ""
    (images / "b.png").write_bytes(png(2, 1, [0, 0]))
    assert not directory_repairs(pair, 0)
    ok = json.loads(run(0, "scan", *pair, *FLAGS))["summary"]
    assert ok["repeated_images"] == 0 and ok["repeated_masks"] == 1
    (images / "b.jpg").write_bytes(b"ambiguous")
    (masks / "b_mask.png").write_bytes(b"ambiguous")
    (masks / "=orphan.png").write_bytes(b"orphan")
    (images / "missing.png").write_bytes(png(1, 1, [0]))
    (masks / "a.png").write_bytes(png(1, 1, [42]))
    for key, data in [("bad", b"broken"), ("void", png(1, 1, [255]))]:
        (images / (key + ".png")).write_bytes(png(1, 1, [len(key)]))
        (masks / (key + ".png")).write_bytes(data)
    pair = (*pair, "--mask-suffix", "_mask")
    full = json.loads(run(1, "scan", *pair, *FLAGS))
    assert full["summary"]["duplicate_check"] == "partial"
    assert full["summary"]["images_checked"] == 4 and full["summary"]["masks_checked"] == 3
    rows = directory_repairs(pair, 1)
    assert len(rows) == full["summary"]["needs_review"] == 6
    for row, entry in zip(rows, full["results"], strict=True):
        assert row["issues"].split(",") == entry["mask"]["issues"]
        assert json.loads(row["image_paths_json"]) == entry["images"]
        assert json.loads(row["mask_paths_json"]) == entry["masks"]
    lookup = {r["sample_id"]: r for r in rows}
    assert lookup["'=orphan"]["issues"] == "ORPHAN_MASK"
    assert lookup["b"]["issues"] == "DUPLICATE_IMAGE,DUPLICATE_MASK"
    assert lookup["a"]["first_label"] == "42" and lookup["a"]["expected_width"] == "2"
    assert lookup["bad"]["issues"] == "INVALID_PNG" and lookup["void"]["issues"] == "ALL_IGNORED"
    assert lookup["missing"]["mask_path"] == "" and lookup["missing"]["issues"] == "MISSING_MASK"
    assert "USAGE" in run(2, "scan", *pair, *FLAGS, "--format", "repairs", "--format", "html")


def id_limits(tmp):
    for index, prefix in enumerate(["", "层/子目录/班组😀"]):
        for units in (127, 128, 129):
            key = prefix + "x" * (units - len(prefix.encode("utf-16-le")) // 2)
            pair = [tmp / f"ids-{index}-{units}-{n}" for n in ("images", "masks")]
            for root in pair:
                file = root / (key + ".png")
                file.parent.mkdir(parents=True)
                file.write_bytes(png(1, 1, [0]))
            if units <= 128:
                assert json.loads(run(0, "scan", *pair, *FLAGS))["results"][0]["sample_id"] == key
                manifest = pair[1] / "list.tsv"
                manifest.write_bytes(run(0, "manifest", *pair).encode())
                run(0, "lint", manifest, *FLAGS)
            else:
                for err in [run(2, "scan", *pair, *FLAGS), run(2, "manifest", *pair)]:
                    assert "BAD_SAMPLE_ID" in err and "128 UTF-16" in err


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
        delivery_scope(Path(scratch))
        id_limits(Path(scratch))
        properties(Path(scratch))
    print("Pairing, duplicate coverage, 15-column repairs, ID limits, HTML, manifest round-trip and 256 randomized cases passed in both orders")
