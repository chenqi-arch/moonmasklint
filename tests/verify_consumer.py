"""Run the exact README example in a fresh module using the zip or registry."""
import argparse
import os
from pathlib import Path
import re
import subprocess
import tempfile
from zipfile import ZipFile


ROOT = Path(__file__).resolve().parents[1]
README = (ROOT / "README.md").read_text(encoding="utf-8")
MODULE = "chenqi-arch/moonmasklint"
VERSION = re.search(r'^version = "([^"]+)"', (ROOT / "moon.mod").read_text(), re.M)[1]


def run(folder, *args):
    subprocess.run(["moon", *args], cwd=folder, check=True, timeout=120)


def verify(folder, published):
    consumer = folder / "consumer"
    consumer.mkdir()
    manifest = consumer / "moon.mod"
    manifest.write_text('name = "review/delivery"\nversion = "0.1.0"\n', encoding="utf-8")
    for language, filename in [("moon.pkg", "moon.pkg"), ("mbt", "delivery_test.mbt")]:
        snippet = README.split(f"```{language}\n")[1].split("```")[0]
        (consumer / filename).write_text(snippet, encoding="utf-8")
    dependency = f"{MODULE}@{VERSION}"
    assert f"moon add {dependency}" in README
    if published:
        if os.environ.get("GITHUB_REF_TYPE") == "tag":
            assert os.environ["GITHUB_REF_NAME"] == f"v{VERSION}"
        run(consumer, "add", dependency)
    else:
        archive = ROOT / "_build/publish" / f"chenqi-arch-moonmasklint-{VERSION}.zip"
        with ZipFile(archive) as package:
            assert {"LICENSE", "README.md", "moon.mod", "repairs.mbt"} <= set(package.namelist())
            package.extractall(folder / "library")
        with manifest.open("a", encoding="utf-8") as stream:
            stream.write(f'import {{ "{dependency}", }}\n')
        run(folder, "work", "init")
        run(folder, "work", "use", "library", "consumer")
    for target in ("wasm", "js"):
        run(consumer, "test", "--target", target, "--deny-warn")
    if published:
        installed = consumer / ".mooncakes" / MODULE
        assert f'version = "{VERSION}"' in (installed / "moon.mod").read_text()
        files = [*ROOT.glob("*.mbt"), *ROOT.glob("cmd/main/*.mbt")]
        files.extend(ROOT / name for name in (
            "README.md", "LICENSE", "moon.pkg", "cmd/main/moon.pkg", "docs/acceptance.md", "tests/verify_dataset.py", "tests/verify_pennfudan.py", "tests/verify_large.py",
        ))
        for source in files:
            relative = source.relative_to(ROOT)
            local = source.read_text(encoding="utf-8")
            assert local == (installed / relative).read_text(encoding="utf-8"), relative
    print(f"Verified {dependency} consumer on Wasm and JS (published={published})")


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("Run verification without Python optimization")
    parser = argparse.ArgumentParser()
    parser.add_argument("--published", action="store_true")
    with tempfile.TemporaryDirectory(prefix="mask-consumer-") as scratch:
        verify(Path(scratch), parser.parse_args().published)
