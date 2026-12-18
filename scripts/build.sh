#!/usr/bin/env bash
# Build step: copy the site into dist/ and generate photos.json from site/photos/.
set -euo pipefail

cd "$(dirname "$0")/.."
rm -rf dist
mkdir -p dist
cp -R site/. dist/

# List every image in photos/ as a JSON array, e.g. ["forest.jpg","ocean.jpg"]
(
  cd dist/photos
  shopt -s nullglob nocaseglob
  files=( *.jpg *.jpeg *.png *.gif *.webp )
  printf '['
  sep=''
  for f in "${files[@]}"; do
    printf '%s"%s"' "$sep" "$f"
    sep=','
  done
  printf ']\n'
) > dist/photos.json

# Stamp the build version (CI sets VERSION, e.g. 1.0.42) so the page can show it
printf '{"version":"%s"}\n' "${VERSION:-dev}" > dist/version.json

echo "Built dist/ with $(ls dist/photos | wc -l | tr -d ' ') photo(s):"
cat dist/photos.json
