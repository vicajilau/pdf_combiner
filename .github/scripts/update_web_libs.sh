#!/usr/bin/env bash
# Updates the versions of the JavaScript libraries that the web implementation
# loads from a CDN to their latest npm release. Requires: curl, jq.
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"

js="lib/web/assets/js/pdf_combiner.js"
dart="lib/pdf_combiner_web.dart"
summary="${SUMMARY_FILE:-/dev/null}"

# update <npm package> <file> <sed regex for the text before the version> <url>...
# In each url, VERSION is replaced to check that the CDN serves the new version.
update() {
  local package="$1" file="$2" prefix="$3"
  shift 3

  local current latest
  current="$(sed -nE "s#.*${prefix}([0-9]+\.[0-9]+\.[0-9]+)/.*#\1#p" "$file" | head -n 1)"
  if [[ -z "$current" ]]; then
    echo "Could not find the version of $package in $file." >&2
    exit 1
  fi
  latest="$(curl -fsS "https://registry.npmjs.org/$package/latest" | jq -r .version)"
  if [[ "$current" == "$latest" ]]; then
    echo "$package $current is up to date."
    return
  fi

  local url
  for url in "$@"; do
    curl -fsSL -o /dev/null "${url//VERSION/$latest}"
  done

  sed -i -E "s#(${prefix})${current//./\\.}/#\1${latest}/#g" "$file"

  local note=""
  if [[ "${current%%.*}" != "${latest%%.*}" ]]; then
    note=" (**major version**: check its browser support)"
  fi
  echo "- \`$package\`: $current to $latest$note" >> "$summary"
  echo "Updated $package from $current to $latest."
}

update pdfjs-dist "$js" 'pdfjs-dist@' \
  "https://cdn.jsdelivr.net/npm/pdfjs-dist@VERSION/legacy/build/pdf.min.mjs" \
  "https://cdn.jsdelivr.net/npm/pdfjs-dist@VERSION/legacy/build/pdf.worker.min.mjs"
update pdf-lib "$dart" 'libs/pdf-lib/' \
  "https://cdnjs.cloudflare.com/ajax/libs/pdf-lib/VERSION/pdf-lib.min.js"
update heic2any "$dart" 'heic2any@' \
  "https://unpkg.com/heic2any@VERSION/dist/heic2any.min.js"
