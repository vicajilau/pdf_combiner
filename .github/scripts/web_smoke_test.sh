#!/usr/bin/env bash
# Runs pdf_combiner.js in headless Chrome against the CDN libraries that the web
# implementation loads: merges two PDFs, renders them, builds a PDF back and
# converts a HEIC image into a PDF.
# Requires: python3, curl and Chrome (or set CHROME to another Chromium binary).
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"

chrome="${CHROME:-google-chrome}"
port="${PORT:-8765}"
dir="$(mktemp -d)"
server=""
browser=""
cleanup() {
  kill $browser $server 2>/dev/null || true
  wait 2>/dev/null || true
  # Chrome's child processes may still be writing its profile for a moment. A
  # failed cleanup must not change the result of the test.
  rm -rf "$dir" 2>/dev/null || { sleep 2; rm -rf "$dir" 2>/dev/null; } || true
}
trap cleanup EXIT

cp lib/web/assets/js/pdf_combiner.js "$dir/"
cp example/assets/document_1.pdf example/assets/document_2.pdf example/assets/sample.heic "$dir/"

{
  echo '<!DOCTYPE html><html><body>'
  # The same script URLs the plugin injects.
  grep -oE "'https://[^']+\.js'" lib/pdf_combiner_web.dart | tr -d "'" |
    sed -E 's#.*#<script src="&"></script>#'
  cat <<'HTML'
<script src="pdf_combiner.js"></script>
<script>
(async () => {
  const load = async (file) => URL.createObjectURL(await (await fetch(file)).blob());
  const config = { width: 0, height: 0 };
  const merged = await combinePDFs([await load('document_1.pdf'), await load('document_2.pdf')]);
  const pages = await convertPdfToImages(merged, config);
  const stitched = await pdfToImage(merged, config);
  const jpegs = await convertPdfToImages(merged, { ...config, format: 'jpg', quality: 70 });
  const type = (await (await fetch(jpegs[0])).blob()).type;
  if (type !== 'image/jpeg') {
    throw new Error(`expected a JPEG, got ${type}`);
  }
  const rebuilt = await createPdfFromImages(pages, { rescale: { width: 0, height: 0 } });
  const size = (await (await fetch(rebuilt)).blob()).size;
  if (pages.length < 2 || stitched.length !== 1 || size === 0) {
    throw new Error(`pages=${pages.length} stitched=${stitched.length} size=${size}`);
  }
  // Exercises heic2any. The type is what tells the plugin that it is a HEIC.
  const heic = await (await fetch('sample.heic')).arrayBuffer();
  const heicUrl = URL.createObjectURL(new Blob([heic], { type: 'image/heic' }));
  const fromHeic = await createPdfFromImages([heicUrl], { rescale: { width: 0, height: 0 } });
  const heicPdf = await PDFLib.PDFDocument.load(await (await fetch(fromHeic)).arrayBuffer());
  if (heicPdf.getPageCount() !== 1) {
    throw new Error(`HEIC produced ${heicPdf.getPageCount()} pages`);
  }
  // A side set to 0 and keepAspectRatio decide the size of the pages.
  const sizeOf = async (rescale, keepAspectRatio) => {
    const url = await createPdfFromImages([pages[0]], { rescale, keepAspectRatio });
    const pdf = await PDFLib.PDFDocument.load(await (await fetch(url)).arrayBuffer());
    const { width, height } = pdf.getPage(0).getSize();
    return [width, height];
  };
  const [ownWidth, ownHeight] = await sizeOf({ width: 0, height: 0 }, true);
  const ratio = ownHeight / ownWidth;
  for (const [rescale, keep, expected] of [
    [{ width: 100, height: 500 }, true, [100, 100 * ratio]],
    [{ width: 100, height: 300 }, false, [100, 300]],
    [{ width: 100, height: 0 }, true, [100, 100 * ratio]],
    [{ width: 0, height: 200 }, true, [200 / ratio, 200]],
  ]) {
    const size = await sizeOf(rescale, keep);
    if (size.some((side, i) => Math.abs(side - expected[i]) > 1)) {
      throw new Error(`rescale ${JSON.stringify(rescale)}: ${size} instead of ${expected}`);
    }
  }
  // A photo stored sideways, as phones do, is placed upright. Its left half is
  // black, so turned 90 degrees clockwise the black half has to be on top.
  const canvas = document.createElement('canvas');
  canvas.width = 40;
  canvas.height = 20;
  const context = canvas.getContext('2d');
  context.fillStyle = 'white';
  context.fillRect(0, 0, 40, 20);
  context.fillStyle = 'black';
  context.fillRect(0, 0, 20, 20);
  const plain = new Uint8Array(await (await new Promise((r) => canvas.toBlob(r, 'image/jpeg'))).arrayBuffer());
  // An APP1 segment with a little endian TIFF header and orientation 6.
  const exif = [0xff, 0xe1, 0, 34, 69, 120, 105, 102, 0, 0, 73, 73, 42, 0, 8, 0, 0, 0,
    1, 0, 0x12, 1, 3, 0, 1, 0, 0, 0, 6, 0, 0, 0, 0, 0, 0, 0];
  const photo = URL.createObjectURL(new Blob(
    [plain.slice(0, 2), new Uint8Array(exif), plain.slice(2)], { type: 'image/jpeg' }));
  const fromPhoto = await createPdfFromImages([photo], { rescale: { width: 0, height: 0 } });
  const [sideways] = await convertPdfToImages(fromPhoto, { width: 20, height: 0 });
  const bitmap = await createImageBitmap(await (await fetch(sideways)).blob());
  const probe = document.createElement('canvas');
  probe.width = bitmap.width;
  probe.height = bitmap.height;
  probe.getContext('2d').drawImage(bitmap, 0, 0);
  const redAt = (x, y) => probe.getContext('2d').getImageData(x, y, 1, 1).data[0];
  if (bitmap.height !== 40 || redAt(10, 10) > 60 || redAt(10, 30) < 200) {
    throw new Error(`EXIF orientation: ${bitmap.width}x${bitmap.height}, ${redAt(10, 10)}, ${redAt(10, 30)}`);
  }
  // Without rescale, an image has one pixel per point.
  const [native] = await convertPdfToImages(await createPdfFromImages([pages[0]], { rescale: { width: 0, height: 0 } }), config);
  const before = await createImageBitmap(await (await fetch(pages[0])).blob());
  const after = await createImageBitmap(await (await fetch(native)).blob());
  if (after.width !== before.width || after.height !== before.height) {
    throw new Error(`round trip: ${after.width}x${after.height} instead of ${before.width}x${before.height}`);
  }
  // A broken file must fail the merge instead of being left out.
  const broken = URL.createObjectURL(new Blob(['%PDF-1.4 broken'], { type: 'application/pdf' }));
  const outcome = await combinePDFs([await load('document_1.pdf'), broken]).then(() => 'merged', () => 'failed');
  if (outcome !== 'failed') {
    throw new Error('A broken PDF was silently left out of the merge');
  }
  return 'SMOKE_OK';
})()
  .catch((error) => `SMOKE_FAILED ${error.stack || error}`)
  .then((result) => fetch('/result', { method: 'POST', body: result }));
</script></body></html>
HTML
} > "$dir/index.html"

# Serves the page and stores the result that it posts back.
cat > "$dir/server.py" <<'PYTHON'
import functools, http.server, pathlib, sys

root = pathlib.Path(sys.argv[2])

class Handler(http.server.SimpleHTTPRequestHandler):
    def do_POST(self):
        body = self.rfile.read(int(self.headers["Content-Length"]))
        (root / "result.txt").write_bytes(body)
        self.send_response(204)
        self.end_headers()

    def log_message(self, *args):
        pass

handler = functools.partial(Handler, directory=str(root))
http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), handler).serve_forever()
PYTHON
python3 -I "$dir/server.py" "$port" "$dir" &
server=$!
curl -fs --retry 10 --retry-connrefused --retry-delay 1 -o /dev/null "http://127.0.0.1:$port/index.html"

"$chrome" --headless=new --disable-gpu --no-first-run --user-data-dir="$dir/profile" \
  --remote-debugging-port=0 "http://127.0.0.1:$port/index.html" >/dev/null 2>&1 &
browser=$!

for _ in $(seq 120); do
  [[ -f "$dir/result.txt" ]] && break
  sleep 1
done

result="$(cat "$dir/result.txt" 2>/dev/null || echo "No result from the page after 120 seconds.")"
if [[ "$result" != "SMOKE_OK" ]]; then
  echo "$result"
  exit 1
fi
echo "Web smoke test passed."
