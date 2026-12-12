#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
vendor="$PWD/.vendor/Mirage"
tag=sdcpp-2026-08-27
commit=9c827230ae354fbcdb99a894284d5f1865bdf9b7
if [[ ! -d "$vendor/.git" ]]; then
  git clone --depth 1 --branch "$tag" https://github.com/haplollc/Mirage.git "$vendor"
fi
test "$(git -C "$vendor" rev-parse HEAD)" = "$commit"
if [[ ! -d "$vendor/Frameworks/sdcpp.xcframework" ]]; then
  temp="$(mktemp -d)"
  trap 'rm -rf "$temp"' EXIT
  url="https://github.com/haplollc/Mirage/releases/download/$tag/sdcpp.xcframework.zip"
  curl -fsSL --retry 3 "$url" -o "$temp/engine.zip"
  mkdir -p "$vendor/Frameworks"
  ditto -x -k "$temp/engine.zip" "$vendor/Frameworks"
fi
test -s "$vendor/Frameworks/sdcpp.xcframework/Info.plist"
python3 - <<'PY'
import subprocess,json,re,pathlib
rev='5158439b30a43cce7c773c2cc6d9ea309848559e'
base=f'https://huggingface.co/jc-builds/Z-Image-Turbo-iOS/raw/{rev}/'
files=[]
for name in ['z-image-turbo-Q3_K_M.gguf','Qwen3-4B-Instruct-2507-Q4_K_M.gguf','ae.safetensors']:
    ptr=subprocess.check_output(['curl','-fsSL','--retry','3','--max-filesize','8192',base+name],text=True)
    files.append(dict(name=name,sha=re.search(r'oid sha256:([0-9a-f]{64})',ptr)[1],size=int(re.search(r'size (\d+)',ptr)[1])))
pathlib.Path('App/Resources/ZWeights.json').write_text(json.dumps(dict(revision=rev,files=files)))
PY
