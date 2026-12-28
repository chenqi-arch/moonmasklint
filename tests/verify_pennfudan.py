"""Optional external acceptance. Supply the official, unmodified archive."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile
from zipfile import ZipFile

from PIL import Image


SHA256 = "9095a9613c95586f1c7f2a327d454833d16e0f5e17e5f83d35027ffd315b48e2"
CLI = Path(__file__).resolve().parents[1] / "_build/js/debug/build/cmd/main/main.js"


def verify(folder, truth, semantic):
    variant = "semantic" if semantic else "instances"
    labels = sorted({label for size, counts in truth.values() for label in counts})
    command = ["node", str(CLI), "scan", str(folder / "images"), str(folder / variant),
               "--mask-suffix", "_mask", "--classes", ",".join(map(str, labels))]
    result = subprocess.run(command, capture_output=True, timeout=180, check=True)
    report = json.loads(result.stdout)
    totals = Counter()
    for record, name in zip(report["results"], sorted(truth), strict=True):
        size, counts = truth[name]
        mask = record["mask"]
        assert record["sample_id"] == name, (record["sample_id"],name,record["images"])
        assert record["expected"] == dict(width=size[0], height=size[1])
        assert (mask["width"], mask["height"]) == size and not mask["issues"]
        assert {c["label"]: c["pixels"] for c in mask["classes"]} == counts
        totals.update(counts)
    stats = report["summary"]
    assert stats["samples"] == stats["decoded"] == 170 and stats["needs_review"] == 0
    assert stats["pixels"] == sum(totals.values())
    assert {c["label"]: c["pixels"] for c in stats["classes"]} == totals
    print(variant, "pairs=170 pixels=", stats["pixels"], "foreground=", stats["pixels"] - totals[0],
          "labels=", labels, "repeated_masks=", stats["repeated_masks"])


def main(archive, folder):
    if not __debug__ or hashlib.sha256(archive.read_bytes()).hexdigest() != SHA256:
        raise ValueError("Use the original PennFudanPed.zip and enable Python assertions")
    for name in ("images", "instances", "semantic"):
        (folder / name).mkdir()
    instances, semantic = {}, {}
    with ZipFile(archive) as source:
        for prefix, count in (("FudanPed", 74), ("PennPed", 96)):
            for i in range(1, count + 1):
                key = f"{prefix}{i:05d}"
                photo = folder / "images" / f"{key}.png"
                mask = folder / "instances" / f"{key}_mask.png"
                photo.write_bytes(source.read(f"PennFudanPed/PNGImages/{photo.name}"))
                mask.write_bytes(source.read(f"PennFudanPed/PedMasks/{mask.name}"))
                with Image.open(photo) as rgb, Image.open(mask) as labels:
                    assert rgb.size == labels.size and labels.mode == "L"
                    counts = {k: n for k, n in enumerate(labels.histogram()) if n}
                    instances[key] = (rgb.size, counts)
                    semantic[key] = (rgb.size, {0: counts[0], 1: sum(counts.values()) - counts[0]})
                    labels.point([0] + [1] * 255).save(folder / "semantic" / mask.name)
    verify(folder, instances, False)
    verify(folder, semantic, True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("archive", type=Path)
    with tempfile.TemporaryDirectory(prefix="pennfudan-") as scratch:
        main(parser.parse_args().archive, Path(scratch))
