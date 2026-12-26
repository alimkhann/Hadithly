#!/usr/bin/env bash
# Stage private preview media without bundling it or touching production.
set -euo pipefail
if [[ $# -lt 1 || $# -gt 2 ]]; then
  echo "Usage: $0 <adb-serial> [debug-package]" >&2
  exit 2
fi
serial="$1"
package="${2:-com.hadithly.app}"
[[ "$package" =~ ^[a-zA-Z0-9_.]+$ ]] || exit 2
repo="$(cd "$(dirname "$0")/.." && pwd)"
source_dir="${HADITHLY_SCENIC_MEDIA:-$HOME/Developer/Artifacts/Hadithly/ScenicMotion-01a2a891-v2}"
audio="$repo/site/assets/audio/hadithly-ambiment.m4a"
for name in WadiRum ErgChebbi AlAhsa Petra Sinai Musandam; do
  [[ -s "$source_dir/$name.mp4" ]] || { echo "Missing $name.mp4" >&2; exit 1; }
done
[[ -s "$audio" ]] || { echo "Missing local Hadithly ambient audio" >&2; exit 1; }
adb -s "$serial" shell "run-as $package mkdir -p files/LivePreviewMedia"
stage() {
  local file="$1" name="$2"
  adb -s "$serial" shell -T "run-as $package sh -c 'cat > files/LivePreviewMedia/$name.tmp && mv files/LivePreviewMedia/$name.tmp files/LivePreviewMedia/$name'" < "$file"
  local original actual
  original="$(shasum -a 256 "$file" | awk '{print $1}')"
  actual="$(adb -s "$serial" shell "run-as $package sha256sum files/LivePreviewMedia/$name" | awk '{print $1}')"
  [[ "$original" == "$actual" ]] || { echo "Checksum mismatch: $name" >&2; exit 1; }
  echo "Verified $name ($original)"
}
for name in WadiRum ErgChebbi AlAhsa Petra Sinai Musandam; do
  stage "$source_dir/$name.mp4" "$name.mp4"
done
stage "$audio" hadithly-ambiment.m4a
