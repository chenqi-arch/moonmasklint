"""Opt-in high-resolution regression. Times exclude generation and include Node startup."""
import argparse
import json
from pathlib import Path
import subprocess
import tempfile
import time

from verify_cli import ROOT, png


def verify(root, count):
    width, height = 2048, 1024
    images, masks = root / "images", root / "masks"
    images.mkdir()
    masks.mkdir()
    # Deterministic, compressible stripes. Half the pixels per class.
    palette = bytes([0, 0, 0, 255, 255, 255])
    for i in range(count):
        name = f"{i:04}.png"
        photo_row = i.to_bytes(2, "big") + bytes(range(256)) * 7 + bytes(range(254))
        (images / name).write_bytes(png(width, height, photo_row * height))
        shift = i % (width // 2)
        row = bytes(shift) + b"\x01" * (width // 2) + bytes(width // 2 - shift)
        (masks / name).write_bytes(png(width, height, row * height, palette if i % 2 else None))
    meter = root / "peak.cjs"
    meter.write_text("process.on('exit',()=>console.error(process.resourceUsage().maxRSS));\n", encoding="utf-8")
    cli = ROOT / "_build/js/release/build/cmd/main/main.js"
    start = time.perf_counter()
    result = subprocess.run(
        ["node", "--require", meter, cli, "scan", images, masks, "--classes", "0,1"],
        capture_output=True, timeout=1800, check=True)
    elapsed = time.perf_counter() - start
    report = json.loads(result.stdout)
    stats = report["summary"]
    total = count * width * height
    assert stats["samples"] == stats["decoded"] == len(report["results"]) == count
    assert stats["pixels"] == total and stats["needs_review"] == 0
    assert stats["duplicate_check"] == "complete"
    assert stats["repeated_images"] == 0 and stats["repeated_masks"] == max(0, count - 1024)
    assert [c["pixels"] for c in stats["classes"]] == [total // 2] * 2
    for item in report["results"]:
        assert [c["pixels"] for c in item["mask"]["classes"]] == [width * height // 2] * 2
    print(f"PASS {count} pairs {width}x{height} pixels={total} elapsed={elapsed:.2f}s "
          f"node_peak_rss={int(result.stderr) / 1024:.1f} MiB")


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("Enable assertions")
    parser = argparse.ArgumentParser()
    parser.add_argument("--count", type=int, default=256)
    count = parser.parse_args().count
    if not 1 <= count <= 4096:
        parser.error("count must be between 1 and 4096")
    with tempfile.TemporaryDirectory(prefix="mask-large-") as folder:
        verify(Path(folder), count)
