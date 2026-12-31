#!/usr/bin/env bash
# Puts the self-hosting server bundle together from builds that already ran:
#   server/worker/build  (worker-build --release)
#   app/build/web        (flutter build web ... --target lib/main_web_d1.dart)
# Usage: server/selfhost/build-bundle.sh <version> <commit> <output dir>
# Writes <output dir>/fogdrop-server-<version>.zip and its .sha256 file.
set -euo pipefail

version=${1:?version}
commit=${2:?commit}
out=${3:?output dir}
root=$(cd "$(dirname "$0")/../.." && pwd)

[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Unexpected version: $version"; exit 1; }
[[ "$commit" =~ ^[0-9a-f]{40}$ ]] || { echo "Unexpected commit: $commit"; exit 1; }
for f in server/worker/build/index.js server/worker/build/index_bg.wasm app/build/web/index.html app/build/web/main.dart.js; do
  test -s "$root/$f" || { echo "Missing $f: build the Worker and the Web app first"; exit 1; }
done
compat=$(sed -n 's/^compatibility_date = "\([0-9-]*\)"$/\1/p' "$root/server/worker/wrangler.toml")
[[ "$compat" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || { echo "No compatibility_date in server/worker/wrangler.toml"; exit 1; }

name="fogdrop-server-$version"
mkdir -p "$out"
out=$(cd "$out" && pwd)
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
dir="$stage/$name"
mkdir -p "$dir/worker"

cp "$root/server/worker/build/index.js" "$root/server/worker/build/index_bg.wasm" "$dir/worker/"
cp -R "$root/app/build/web" "$dir/web"
cp -R "$root/server/worker/migrations" "$dir/migrations"
cp "$root/server/selfhost/setup.mjs" "$root/server/selfhost/package.json" "$root/server/selfhost/package-lock.json" "$dir/"
cp "$root/server/selfhost/README.md" "$dir/README.md"
cp "$root/LICENSE" "$dir/LICENSE"
printf '{\n  "version": "%s",\n  "commit": "%s",\n  "compatibility_date": "%s"\n}\n' "$version" "$commit" "$compat" > "$dir/bundle.json"

# Same bytes for the same inputs: fixed times and a sorted file list.
find "$dir" -exec touch -h -d '1980-01-01T00:00:00Z' {} +
rm -f "$out/$name.zip"
(cd "$stage" && find "$name" -print | LC_ALL=C sort | zip -X -q -@ "$out/$name.zip")
(cd "$out" && sha256sum "$name.zip" > "$name.zip.sha256")
cat "$out/$name.zip.sha256"
