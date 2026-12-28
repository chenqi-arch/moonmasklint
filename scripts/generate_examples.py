"""Generate small synthetic PNG masks with explicitly chosen stored labels."""

from pathlib import Path
import struct
import zlib


ROOT = Path(__file__).resolve().parent.parent / "examples"
HEADER = "sample_id\tmask_path\twidth\theight\n"


def chunk(kind, content):
    return (
        struct.pack(">I", len(content))
        + kind
        + content
        + struct.pack(">I", zlib.crc32(kind + content))
    )


def png(width, height, labels, palette=None):
    assert len(labels) == width * height
    color_type = 3 if palette is not None else 0
    header = struct.pack(">IIBBBBB", width, height, 8, color_type, 0, 0, 0)
    rows = b"".join(
        b"\0" + bytes(labels[y * width : (y + 1) * width])
        for y in range(height)
    )
    palette_chunk = chunk(b"PLTE", palette) if palette is not None else b""
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", header)
        + palette_chunk
        + chunk(b"IDAT", zlib.compress(rows, level=9))
        + chunk(b"IEND", b"")
    )


def case(name, samples):
    folder = ROOT / name
    (folder / "masks").mkdir(parents=True, exist_ok=True)
    lines = [HEADER]
    for sample, filename, expected, image in samples:
        relative = f"masks/{filename}"
        (folder / relative).write_bytes(image)
        lines.append(f"{sample}\t{relative}\t{expected[0]}\t{expected[1]}\n")
    (folder / "manifest.tsv").write_bytes("".join(lines).encode("utf-8"))


if __name__ == "__main__":
    palette = bytes([32, 64, 96] * 256)
    case("palette", [("field-01", "巡检 掩膜.png", (3, 2), png(3, 2, [0, 1, 255, 1, 0, 255], palette))])
    case("crop", [("crop-01", "small.png", (4, 2), png(2, 2, [0, 7, 1, 0]))])
    case("void", [
        ("void", "void.png", (2, 2), png(2, 2, [255] * 4)),
        ("background", "background.png", (2, 2), png(2, 2, [0] * 4)),
    ])

    # Tiny synthetic directory delivery with one valid pair, one cropped
    # mask, a missing mask, and an orphan from another collection.
    images = ROOT / "delivery/images"
    masks = ROOT / "delivery/masks"
    images.mkdir(parents=True, exist_ok=True)
    masks.mkdir(parents=True, exist_ok=True)
    (images / "lane.png").write_bytes(png(3, 2, [10, 11, 12, 13, 14, 15]))
    (images / "crop.png").write_bytes(png(4, 2, list(range(8))))
    (images / "missing.png").write_bytes(png(1, 1, [70]))
    (masks / "lane_mask.png").write_bytes(png(3, 2, [0, 1, 1, 0, 255, 0], palette))
    (masks / "crop_mask.png").write_bytes(png(2, 2, [0, 7, 1, 0]))
    (masks / "orphan_mask.png").write_bytes(png(1, 1, [1]))
