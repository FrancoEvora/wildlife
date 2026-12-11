#!/usr/bin/env bash
set -euo pipefail
target="${1:?Informe o caminho do ZIP}"
revision=04a6a0bdd66fb8da470c14e56d762343ef579d88
archive=coreml-stable-diffusion-v1-5-palettized_split_einsum_v2_compiled.zip
url="https://huggingface.co/apple/coreml-stable-diffusion-v1-5-palettized/resolve/$revision/$archive"
digest=49a6ac1f62e12a2b3e426730d686fa466e30cba11c03b85305775714fb9814ec
mkdir -p "$(dirname "$target")"
curl --fail --silent --show-error --location --retry 3 "$url" -o "$target"
printf '%s  %s\n' "$digest" "$target" | shasum -a 256 --check
unzip -Z1 "$target" | awk 'NR <= 15 {print}'
