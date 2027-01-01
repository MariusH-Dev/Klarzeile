#!/usr/bin/env python3
"""Stage pinned model resources at build time. Never include a Hub cache or credentials."""
import argparse
import concurrent.futures
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
STAGE = ROOT / ".build" / "BundledModels"


def resources():
    lock = json.loads((ROOT / "Configuration" / "Models.lock.json").read_text())
    for repo, info in lock.items():
        revision = info["revision"]
        for name, (size, digest) in info["files"].items():
            gemma = repo.startswith("mlx-community/")
            group = "Mac" if gemma or "large-v3" in repo or "large-v3" in name else "Shared"
            relative = Path("Gemma" if gemma else "models/" + repo) / name
            if relative.is_absolute() or ".." in relative.parts:
                raise ValueError(f"Invalid model path: {relative}")
            yield group, relative, size, digest, f"https://huggingface.co/{repo}/resolve/{revision}/{name}"


def matches(path, size, digest):
    if not path.is_file() or path.stat().st_size != size:
        return False
    # Hub LFS objects use SHA-256. Small files use their Git blob object ID.
    h = hashlib.sha256() if len(digest) == 64 else hashlib.sha1(f"blob {size}\0".encode())
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest() == digest


def check_tokenizer(path):
    # The tokenizer libraries assume valid BPE merge tables. Catch broken
    # upstream revisions before signing, including future lockfile updates.
    if path.name != "tokenizer.json":
        return
    model = json.loads(path.read_text(encoding="utf-8")).get("model", {})
    if model.get("type") != "BPE" or not model.get("merges") or not model.get("vocab"):
        raise ValueError(f"Incomplete tokenizer: {path}")


def stage(resource, verify_only):
    group, relative, size, digest, url = resource
    destination = STAGE / group / "Models" / relative
    if destination.is_symlink():
        raise ValueError(f"Unexpected symlink: {destination}")
    if matches(destination, size, digest):
        check_tokenizer(destination)
        return
    if verify_only:
        raise ValueError(f"Missing or invalid model file: {destination}")
    destination.parent.mkdir(parents=True, exist_ok=True)
    print(f"Fetching {relative}", flush=True)
    with tempfile.TemporaryDirectory(dir=destination.parent) as temp:
        file = Path(temp) / "download"
        subprocess.run(["curl", "-q", "--fail", "--silent", "--show-error", "--location",
                        "--proto", "=https", "--retry", "4", "--connect-timeout", "20",
                        "--speed-limit", "1024", "--speed-time", "90", "--output", str(file), url],
                       check=True)
        if not matches(file, size, digest):
            raise ValueError(f"Unexpected model contents: {relative}")
        os.replace(file, destination)
        check_tokenizer(destination)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--mac", action="store_true", help="Also include Large v3 Turbo and Gemma")
    parser.add_argument("--verify-only", action="store_true", help="Never access the network")
    parser.add_argument("--check-bundle", type=Path, help="Verify packaged Models without downloading")
    args = parser.parse_args()
    groups = ["Shared", "Mac"] if args.mac else ["Shared"]
    files = [r for r in resources() if r[0] in groups]
    if args.check_bundle:
        base = args.check_bundle
        expected = {base / path for _, path, *_ in files}
        for entry in [base, *base.rglob("*")]:
            if entry.is_symlink() or (entry.is_file() and entry not in expected):
                raise ValueError(f"Unexpected resource: {entry}")
        for _, path, size, digest, _ in files:
            if not matches(base / path, size, digest):
                raise ValueError(f"Missing or invalid bundled resource: {path}")
            check_tokenizer(base / path)
        print(f"Verified {len(expected)} packaged model files.")
        return
    if STAGE.is_symlink():
        raise ValueError(f"Unexpected symlink: {STAGE}")
    expected = {STAGE / g / "Models" / p for g, p, *_ in files}
    for group in groups:
        base = STAGE / group
        for path in [base, *base.rglob("*")]:
            if path.is_symlink() or (path.is_file() and path not in expected):
                raise ValueError(f"Unexpected file in staged resources: {path}")
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        list(pool.map(lambda item: stage(item, args.verify_only), files))
    print(f"Verified {len(files)} model files ({sum(r[2] for r in files):,} bytes).")


if __name__ == "__main__":
    main()
