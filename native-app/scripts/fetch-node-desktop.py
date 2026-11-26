#!/usr/bin/env python3
"""
Fetches Node.js binaries for desktop bundling (Windows/Linux) and prepares
native-app/server_runtime/<platform>/.

Usage:
  python fetch-node-desktop.py --platform windows --arch x64
  python fetch-node-desktop.py --platform linux --arch x64
  python fetch-node-desktop.py --all
"""
import argparse
import io
import json
import os
import shutil
import tarfile
import urllib.request
import zipfile
from pathlib import Path

NODE_VERSION = "22.16.0"
BASE = f"https://nodejs.org/dist/v{NODE_VERSION}"
TARGETS = {
    ("windows", "x64"): f"node-v{NODE_VERSION}-win-x64.zip",
    ("linux", "x64"): f"node-v{NODE_VERSION}-linux-x64.tar.xz",
}
SCRIPT_DIR = Path(__file__).resolve().parent
APP_DIR = SCRIPT_DIR.parent
RUNTIME_DIR = APP_DIR / "server_runtime"


def fetch(url: str) -> bytes:
    print(f"Downloading {url}")
    req = urllib.request.Request(url, headers={"User-Agent": "dango-native/1.0"})
    with urllib.request.urlopen(req, timeout=120) as r:
        return r.read()


def extract_zip(data: bytes, dest: Path, top: str):
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        for m in z.infolist():
            name = m.filename.replace("\\", "/")
            if not name.startswith(top + "/"):
                continue
            rel = name[len(top) + 1 :]
            if not rel or rel.endswith("/"):
                continue
            out = dest / rel
            out.parent.mkdir(parents=True, exist_ok=True)
            with z.open(m) as src, open(out, "wb") as dst:
                shutil.copyfileobj(src, dst)


def extract_tar_xz(data: bytes, dest: Path, top: str):
    import lzma
    with tarfile.open(fileobj=io.BytesIO(lzma.decompress(data)), mode="r:") as tf:
        for m in tf.getmembers():
            name = m.name.replace("\\", "/")
            if not name.startswith(top + "/"):
                continue
            rel = name[len(top) + 1 :]
            if not rel:
                continue
            out = dest / rel
            if m.isdir():
                out.mkdir(parents=True, exist_ok=True)
            elif m.issym() or m.islnk():
                target = os.path.normpath(os.path.join(os.path.dirname(rel), m.linkname))
                tgt = dest / target
                if tgt.exists() and tgt.is_file():
                    out.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copy2(tgt, out)
            elif m.isfile():
                out.parent.mkdir(parents=True, exist_ok=True)
                src = tf.extractfile(m)
                if src:
                    with open(out, "wb") as f:
                        shutil.copyfileobj(src, f)
                if m.mode & 0o111:
                    os.chmod(out, 0o755)


def prepare(platform: str, arch: str):
    key = (platform, arch)
    if key not in TARGETS:
        raise SystemExit(f"Unsupported target {key}")
    archive = TARGETS[key]
    top = archive.rsplit(".", 1)[0]
    if platform == "linux":
        top = archive.replace(".tar.xz", "")
    dest = RUNTIME_DIR / platform / arch
    node_name = "node.exe" if platform == "windows" else "bin/node"
    node_path = dest / node_name
    if node_path.exists():
        print(f"Node already present: {node_path}")
        return
    if dest.exists():
        shutil.rmtree(dest)
    dest.mkdir(parents=True, exist_ok=True)
    data = fetch(f"{BASE}/{archive}")
    if archive.endswith(".zip"):
        extract_zip(data, dest, top)
    else:
        extract_tar_xz(data, dest, top)
    # Keep runtime small: node binary + license; npm not needed for prod server dist.
    keep = {"node.exe", "LICENSE", "bin", "lib"}
    for child in list(dest.iterdir()):
        if child.name in keep:
            continue
        if child.is_dir():
            shutil.rmtree(child)
        else:
            child.unlink()
    if platform == "linux":
        bin_dir = dest / "bin"
        lib_dir = dest / "lib"
        for child in list(dest.iterdir()):
            if child.name not in {"bin", "lib", "LICENSE"}:
                if child.is_dir():
                    shutil.rmtree(child)
                else:
                    child.unlink()
        # keep only node binary in bin
        if bin_dir.exists():
            for child in list(bin_dir.iterdir()):
                if child.name != "node":
                    if child.is_dir():
                        shutil.rmtree(child)
                    else:
                        child.unlink()
    print(f"Prepared {dest}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--platform")
    ap.add_argument("--arch", default="x64")
    ap.add_argument("--all", action="store_true")
    args = ap.parse_args()
    targets = list(TARGETS.keys()) if args.all else [(args.platform, args.arch)]
    for p, a in targets:
        if not p:
            raise SystemExit("--platform required")
        prepare(p, a)


if __name__ == "__main__":
    main()
