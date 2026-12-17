"""Run the built CLI against fixed examples and an independent pixel oracle."""

from collections import Counter
import json
from pathlib import Path
import random
import runpy
import struct
import subprocess
import tempfile
import zlib


ROOT = Path(__file__).resolve().parent.parent
CLI = ROOT / "_build/js/debug/build/cmd/main/main.js"
GEN = runpy.run_path(str(ROOT / "scripts/generate_examples.py"))
HEADER, png, chunk = GEN["HEADER"], GEN["png"], GEN["chunk"]
CHECKS = 0


def invoke(
    manifest, code, options=("--classes", "0,1", "--ignore", "255"), error=None, *,
    preload=None, command="lint",
):
    global CHECKS
    node_options = ["--require", str(preload)] if preload else []
    result = subprocess.run(
        ["node", *node_options, str(CLI), command, str(manifest), *options],
        cwd=ROOT, capture_output=True, timeout=20, check=False,
    )
    assert result.returncode == code, (manifest, result.returncode, result.stderr)
    CHECKS += 1
    if code == 2:
        assert not result.stdout and error.encode() in result.stderr, result
        return None, b""
    assert not result.stderr, result.stderr
    if command == "repairs":
        lines = result.stdout.decode("utf-8").splitlines()
        assert lines[0] == (
            "sample_id\tmanifest_line\tmask_path\tissues\texpected_width\t"
            "expected_height\twidth\theight\tfirst_row\tfirst_column\tfirst_label"
        )
        rows = [line.split("\t") for line in lines[1:]]
        assert all(len(row) == 11 for row in rows)
        return rows, result.stdout
    report = json.loads(result.stdout)
    assert report["schema"] == "moonmasklint.audit.v1"
    assert report["status"] == ("PASS" if code == 0 else "REVIEW")
    assert report["samples"] == len(report["results"])
    assert report["needs_review"] == sum(
        row["mask"]["status"] == "REVIEW" for row in report["results"]
    )
    return report["results"], result.stdout


def manifest(folder, rows):
    location = folder / "manifest.tsv"
    location.write_bytes((HEADER + "".join(rows)).encode("utf-8"))
    return location


def examples():
    palette = ROOT / "examples/palette/manifest.tsv"
    assert invoke(palette, 0, command="repairs")[0] == []
    rows, output = invoke(palette, 0)
    assert rows[0]["mask"]["classes"] == [{"label": 0, "pixels": 2}, {"label": 1, "pixels": 2}]
    assert rows[0]["mask"]["ignored_pixels"] == 2
    assert invoke(palette, 0)[1] == output
    rows, _ = invoke(palette, 1, ("--classes", "0,1"))
    mask = rows[0]["mask"]
    assert mask["unknown_pixels"] == 2 and mask["ignored_pixels"] == 0
    assert mask["first_unknown"] == dict(row=0, column=2, label=255)

    crop, _ = invoke(ROOT / "examples/crop/manifest.tsv", 1)
    assert crop[0]["expected_width"] == 4 and crop[0]["mask"]["width"] == 2
    assert crop[0]["mask"]["issues"] == ["SIZE_MISMATCH", "UNKNOWN_LABEL"]
    assert crop[0]["mask"]["first_unknown"] == dict(row=0, column=1, label=7)
    void, _ = invoke(ROOT / "examples/void/manifest.tsv", 1)
    assert [row["mask"]["issues"] for row in void] == [["ALL_IGNORED"], []]
    assert void[0]["mask"]["ignored_pixels"] == 4
    invoke(palette, 2, ("--classes", "0,0"), "DUPLICATE_CLASS")
    invoke(palette, 2, ("--classes", "0,255", "--ignore", "255"), "IGNORE_IS_CLASS")


def invalid_inputs(folder):
    path = manifest(folder, ["a\t../wrong.png\t1\t1\n"])
    invoke(path, 2, error="BAD_PATH line=2")
    path = manifest(folder, ["a\tx.png\t1\t1\na\ty.png\t1\t1\n"])
    invoke(path, 2, error="DUPLICATE_SAMPLE line=3")
    path.write_bytes(HEADER.encode() + b"\xff")
    invoke(path, 2, error="INVALID_UTF8")
    invoke(path, 2, error="INVALID_UTF8", command="repairs")
    with path.open("wb") as handle:
        handle.truncate(1_048_577)
    invoke(path, 2, error="MANIFEST_TOO_LARGE")

    good = png(1, 1, [0])
    (folder / "valid.png").write_bytes(good)
    (folder / "broken.png").write_bytes(good[:-1])
    (folder / "invalid-index.png").write_bytes(png(1, 1, [1], bytes([0, 0, 0])))
    head = struct.pack(">IIBBBBB", 1, 1, 8, 2, 0, 0, 0)
    rgb = good[:8] + chunk(b"IHDR", head) + chunk(b"IDAT", zlib.compress(b"\0\0\0\0")) + chunk(b"IEND", b"")
    (folder / "rgb.png").write_bytes(rgb)
    with (folder / "oversize.png").open("wb") as handle:
        handle.truncate(25_165_825)
    files = ["missing", "broken", "rgb", "oversize", "invalid-index", "valid"]
    path = manifest(folder, [f"{name}\t{name}.png\t1\t1\n" for name in files])
    rows, _ = invoke(path, 1)
    assert [row["manifest_line"] for row in rows] == list(range(2, 8))
    assert [row["mask"]["issues"] for row in rows] == [
        ["MASK_READ_FAILED"], ["INVALID_PNG"], ["UNSUPPORTED_PNG"], ["MASK_LIMIT"],
        ["INVALID_PNG"], [],
    ]

    repairs, _ = invoke(path, 1, command="repairs")
    assert [row[0] for row in repairs] == files[:-1]
    assert all(row[6:] == [""] * 5 for row in repairs)
    assert repairs[0][3] == "MASK_READ_FAILED"
    assert repairs[1][3] == "INVALID_PNG"


def unicode_rows(folder):
    valid = "巡检一\t正常.png\t1\t1\n"
    for mark in ("\u0085", "\u2028", "\u2029"):
        for row, error in (
            (f"a{mark}b\tx.png\t1\t1\n", "BAD_SAMPLE_ID"),
            (f"a\tx{mark}y.png\t1\t1\n", "BAD_PATH"),
        ):
            path = manifest(folder, [valid, row])
            for command in ("lint", "repairs"):
                invoke(path, 2, error=f"{error} line=3", command=command)
    rows, _ = invoke(manifest(folder, [valid]), 1, command="repairs")
    assert rows == [["巡检一", "2", "正常.png", "MASK_READ_FAILED", "1", "1", "", "", "", "", ""]]


def image_boundaries(folder):
    gray = png(1, 1, [0])
    indexed = png(1, 1, [0], bytes(3))
    palette = chunk(b"PLTE", bytes(3))
    data = indexed[33 + len(palette):-12]
    cases = {
        "extra-palette": gray[:33] + palette + gray[33:],
        "duplicate": indexed[:33] + palette + indexed[33:],
        "late-palette": indexed[:33] + data + palette + indexed[-12:],
        "trailing": gray + b"x",
    }
    rows = []
    for name, payload in cases.items():
        (folder / f"{name}.png").write_bytes(payload)
        rows.append(f"{name}\t{name}.png\t1\t1\n")
    for height in (2048, 2049):
        head = struct.pack(">IIBBBBB", 8192, height, 8, 0, 0, 0, 0)
        compressed = zlib.compress(bytes(8193 * height))
        payload = gray[:8] + chunk(b"IHDR", head) + chunk(b"IDAT", compressed) + gray[-12:]
        (folder / f"{height}.png").write_bytes(payload)
        rows.append(f"height-{height}\t{height}.png\t8192\t2048\n")
    results, _ = invoke(manifest(folder, rows), 1)
    assert [row["mask"]["issues"] for row in results] == (
        [["INVALID_PNG"]] * len(cases) + [[], ["MASK_LIMIT"]]
    )
    assert results[-2]["mask"]["classes"] == [{"label": 0, "pixels": 16777216}]


def manifest_byte_limit(folder):
    def put_unicode_manifest(size):
        header = "\ufeff" + HEADER.removesuffix("\n") + "\r\n"
        per_row, extra = divmod(size - len(header.encode()), 1024)
        rows = []
        for row in range(1024):
            prefix, suffix = f"{row}\t巡检🚆é", ".png\t1\t1\n"
            count, tail = divmod(
                per_row + (row < extra) - len((prefix + suffix).encode()), 3,
            )
            rows.append(prefix + "图" * count + "x" * tail + suffix)
        path = folder / "manifest.tsv"
        path.write_bytes((header + "".join(rows)).encode())
        assert path.stat().st_size == size
        return path

    rows, _ = invoke(put_unicode_manifest(1_048_576), 1)
    assert len(rows) == 1024
    assert all(row["mask"]["issues"] == ["MASK_READ_FAILED"] for row in rows)
    invoke(put_unicode_manifest(1_048_577), 2, error="MANIFEST_TOO_LARGE line=0")


def file_identity_check(folder):
    good = png(1, 1, [0])
    (folder / "identity.png").write_bytes(good)
    (folder / "revision.png").write_bytes(good)
    (folder / "unchanged.png").write_bytes(good)
    path = manifest(folder, [
        "first\tidentity.png\t1\t1\n",
        "second\trevision.png\t1\t1\n",
        "third\tunchanged.png\t1\t1\n",
    ])
    rows, _ = invoke(path, 1, preload=ROOT / "tests/fd_identity_fixture.cjs")
    assert rows[0]["mask"]["issues"] == ["MASK_INPUT_CHANGED"]
    assert rows[0]["mask"]["width"] is None
    assert rows[1]["mask"]["issues"] == ["MASK_INPUT_CHANGED"]
    assert rows[1]["mask"]["width"] is None
    assert rows[2]["mask"]["status"] == "PASS"


def independent_batch(folder):
    rng = random.Random(12011)
    rows, truth = [], []
    for i in range(512):
        w, h = rng.randrange(3, 20), rng.randrange(2, 15)
        labels = rng.choices([0, 1, 2, 7, 255], k=w * h)
        if i % 8 in (2, 3):
            labels = [label if label != 7 else 1 for label in labels]
        if i % 8 in (0, 1):
            labels = [255] * (w * h)
        palette = bytes([31, 63, 95] * 256) if i % 2 == 0 else None
        file = f"sample-{i}.png"
        (folder / file).write_bytes(png(w, h, labels, palette))
        wrong_size = i % 11 == 0
        rows.append(f"id-{i}\t{file}\t{w + int(wrong_size)}\t{h}\n")
        truth.append((w, h, wrong_size, labels))
    path = manifest(folder, rows)
    flags = ("--classes", "0,1,2", "--ignore", "255")
    reports, output = invoke(path, 1, flags)
    assert invoke(path, 1, flags)[1] == output
    expected_repairs = []
    for index, (row, (w, h, wrong_size, labels)) in enumerate(zip(reports, truth, strict=True)):
        assert row["sample_id"] == f"id-{index}" and row["manifest_line"] == index + 2
        mask = row["mask"]
        counts = Counter(labels)
        issues = ["SIZE_MISMATCH"] if wrong_size else []
        if counts[7]:
            issues.append("UNKNOWN_LABEL")
        if counts[255] == w * h:
            issues.append("ALL_IGNORED")
        assert (mask["width"], mask["height"], mask["issues"]) == (w, h, issues)
        assert {c["label"]: c["pixels"] for c in mask["classes"]} == {
            k: counts[k] for k in (0, 1, 2) if counts[k]
        }
        assert (mask["ignored_pixels"], mask["unknown_pixels"]) == (counts[255], counts[7])
        first = labels.index(7) if counts[7] else None
        assert mask["first_unknown"] == (
            None if first is None else dict(row=first // w, column=first % w, label=7)
        )
        assert row["mask_path"] == f"sample-{index}.png"
        assert (row["expected_width"], row["expected_height"]) == (w + wrong_size, h)
        assert mask["status"] == ("REVIEW" if issues else "PASS")
        if issues:
            position = ["", "", ""] if first is None else [str(first // w), str(first % w), "7"]
            expected_repairs.append([
                f"id-{index}", str(index + 2), f"sample-{index}.png", ",".join(issues),
                str(w + wrong_size), str(h), str(w), str(h), *position,
            ])
    repairs, tsv = invoke(path, 1, flags, command="repairs")
    assert len(truth) == len(reports) == 512
    assert len(repairs) == 394
    assert sum(row["mask"]["status"] == "PASS" for row in reports) == 118
    assert repairs == expected_repairs
    assert invoke(path, 1, flags, command="repairs")[1] == tsv
    print(f"Independent JSON and TSV checks passed: {len(truth)} masks, {len(repairs)} repairs")


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("Run verification without Python optimization")
    examples()
    with tempfile.TemporaryDirectory(prefix="moonmasklint-") as scratch:
        invalid_inputs(Path(scratch))
        image_boundaries(Path(scratch))
        manifest_byte_limit(Path(scratch))
        file_identity_check(Path(scratch))
        independent_batch(Path(scratch))
        assert CHECKS == 23, CHECKS
        unicode_rows(Path(scratch))
    assert CHECKS == 36, CHECKS
    print(f"CLI acceptance passed checks={CHECKS}")
