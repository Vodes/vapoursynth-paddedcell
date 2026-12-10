#!/usr/bin/env bash
set -euo pipefail

dnf install -y clang

case "$(uname -m)" in
    x86_64)  ODIN_ARCH="amd64" ;;
    aarch64) ODIN_ARCH="arm64" ;;
    *)
        echo "Unsupported Linux architecture: $(uname -m)" >&2
        exit 1
        ;;
esac

DOWNLOAD_URL="$(python3 - "$ODIN_ARCH" <<'PY'
import json
import os
import sys
import urllib.request

arch = sys.argv[1]
prefix = f"odin-linux-{arch}-"
headers = {"User-Agent": "vapoursynth-paddedcell-ci", "Accept": "application/vnd.github+json"}
if token := os.environ.get("GITHUB_TOKEN"):
    headers["Authorization"] = f"Bearer {token}"

req = urllib.request.Request("https://api.github.com/repos/odin-lang/Odin/releases/latest", headers=headers)
with urllib.request.urlopen(req) as resp:
    release = json.load(resp)

for asset in release.get("assets", []):
    name = asset.get("name", "")
    if name.startswith(prefix) and name.endswith(".tar.gz"):
        print(asset["browser_download_url"])
        break
else:
    raise SystemExit(f"No Odin Linux asset matching {prefix}*.tar.gz in latest release")
PY
)"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

curl -fsSL "$DOWNLOAD_URL" -o "$TMP_DIR/odin.tar.gz"
mkdir -p "$TMP_DIR/extract"
tar -xzf "$TMP_DIR/odin.tar.gz" -C "$TMP_DIR/extract"

ODIN_BIN="$(find "$TMP_DIR/extract" -maxdepth 2 -type f -name odin | head -n 1)"
if [[ -z "$ODIN_BIN" ]]; then
    echo "Extracted archive did not contain an 'odin' binary" >&2
    exit 1
fi

rm -rf /opt/odin
mv "$(dirname "$ODIN_BIN")" /opt/odin
/opt/odin/odin version
