#!/usr/bin/env bash
# Updates the vendored PDFium binaries and headers for Linux and Windows using
# the latest release of https://github.com/bblanchon/pdfium-binaries.
# Requires: gh (authenticated), tar, sha256sum. Run it from anywhere in the repo.
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"

repo="bblanchon/pdfium-binaries"
version_file=".github/pdfium-version"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

gh api "repos/$repo/releases/latest" > "$work/release.json"
tag="$(jq -r .tag_name "$work/release.json")"

for platform in linux-x64 win-x64; do
  asset="pdfium-$platform.tgz"
  gh release download "$tag" --repo "$repo" --pattern "$asset" --dir "$work"

  digest="$(jq -r --arg name "$asset" '.assets[] | select(.name == $name) | .digest' "$work/release.json")"
  echo "${digest#sha256:}  $work/$asset" | sha256sum --check --quiet

  mkdir "$work/$platform"
  tar -xzf "$work/$asset" -C "$work/$platform"
done

# shellcheck disable=SC1091
source <(tr -d '\r' < "$work/linux-x64/VERSION")
latest="$MAJOR.$MINOR.$BUILD.$PATCH"

if [[ "$latest" == "$(cat "$version_file")" ]]; then
  echo "PDFium $latest is already vendored."
  exit 0
fi

for dir in linux/include/pdfium windows/include/pdfium; do
  rm -rf "$dir"
  mkdir -p "$dir/cpp"
done
cp "$work"/linux-x64/include/*.h linux/include/pdfium/
cp "$work"/linux-x64/include/cpp/*.h linux/include/pdfium/cpp/
cp "$work"/win-x64/include/*.h windows/include/pdfium/
cp "$work"/win-x64/include/cpp/*.h windows/include/pdfium/cpp/

cp "$work/linux-x64/lib/libpdfium.so" linux/libpdfium.so
cp "$work/win-x64/bin/pdfium.dll" windows/pdfium.dll
cp "$work/win-x64/lib/pdfium.dll.lib" windows/pdfium.dll.lib

# Licenses of PDFium and its dependencies, required to redistribute the binaries.
licenses="third_party/pdfium"
rm -rf "$licenses"
mkdir -p "$licenses/licenses"
cp "$work/linux-x64/LICENSE" "$licenses/LICENSE"
for platform in linux-x64 win-x64; do
  cp "$work/$platform"/licenses/* "$licenses/licenses/"
done

echo "$latest" > "$version_file"
echo "Updated PDFium to $latest."
