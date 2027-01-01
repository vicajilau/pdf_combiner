// The legacy build keeps support for browsers without the latest JavaScript features.
const PDFJS_BASE = 'https://cdn.jsdelivr.net/npm/pdfjs-dist@6.5.438/legacy/build';

// PDF.js is only distributed as an ES module, so it is imported on demand.
async function loadPdfJs() {
  const pdfjsLib = await import(`${PDFJS_BASE}/pdf.min.mjs`);
  pdfjsLib.GlobalWorkerOptions.workerSrc = `${PDFJS_BASE}/pdf.worker.min.mjs`;
  return pdfjsLib;
}

async function combinePDFs(blobUrls) {
  const { PDFDocument } = PDFLib;
  const mergedPdf = await PDFDocument.create();

  for (const blobUrl of blobUrls) {
    // A file that cannot be read makes the whole merge fail: skipping it would
    // silently return an incomplete document.
    const response = await fetch(blobUrl);
    if (!response.ok) {
      throw new Error(`Error downloading the blob from the URL: ${blobUrl}`);
    }
    const pdf = await PDFDocument.load(await response.arrayBuffer());
    const copiedPages = await mergedPdf.copyPages(pdf, pdf.getPageIndices());
    copiedPages.forEach((page) => mergedPdf.addPage(page));
  }

  // Generate combined pdfs
  const mergedPdfBytes = await mergedPdf.save();

  // build a blob to combined pdf
  const blob = new Blob([mergedPdfBytes], { type: 'application/pdf' });
  const url = URL.createObjectURL(blob);

  return url; // Return url from combined object
}

async function createPdfFromImages(imageBlobs, config) {
  const { PDFDocument } = PDFLib;
  // Create a new pdf document
  const pdfDoc = await PDFDocument.create();

  // iterate into image blobs
  for (const blob of imageBlobs) {
    const response = await fetch(blob);
    // read blob like an arraybuffer
    const mimeType = response.headers.get('Content-Type') || 'application/octet-stream';
    let image;
    const arrayBuffer = await response.arrayBuffer();

    if (mimeType !== 'image/heic') {
      if (mimeType === 'image/png') {
        image = await pdfDoc.embedPng(arrayBuffer);
      } else if (mimeType === 'image/jpeg' || mimeType === 'image/jpg') {
        image = await pdfDoc.embedJpg(await uprightJpeg(arrayBuffer));
      }
    } else {
      if (mimeType === 'image/heic') {
        const convertedBlob = await heic2any({
          blob: new Blob([arrayBuffer], { type: 'image/heic' }),
          toType: 'image/jpeg'
        });
        const convertedArrayBuffer = await convertedBlob.arrayBuffer();
        image = await pdfDoc.embedJpg(convertedArrayBuffer);
      } else {
        throw new Error(`Image format not supported: ${mimeType}`);
      }
    }

    const imageScaled = scaleImage(image, config);
    const page = pdfDoc.addPage([imageScaled.scaledWidth, imageScaled.scaledHeight]);

    // draw image into page
    page.drawImage(image, {
      x: 0,
      y: 0,
      width: imageScaled.scaledWidth,
      height: imageScaled.scaledHeight,
    });
  }

  const pdfBytes = await pdfDoc.save();
  const url = URL.createObjectURL(new Blob([pdfBytes], { type: 'application/pdf' }));
  return url;
}

// Returns the orientation, from 1 to 8, of the EXIF data of a JPEG.
function jpegOrientation(buffer) {
  const view = new DataView(buffer);
  let position = 2;
  while (position + 4 <= view.byteLength && view.getUint8(position) === 0xff) {
    const marker = view.getUint8(position + 1);
    const length = view.getUint16(position + 2);
    if (marker === 0xda || length < 2 || position + 2 + length > view.byteLength) {
      break;
    }
    // APP1 with the "Exif" header.
    if (marker === 0xe1 && length >= 16 && view.getUint32(position + 4) === 0x45786966) {
      const tiff = position + 10;
      const little = view.getUint8(tiff) === 0x49;
      const directory = tiff + view.getUint32(tiff + 4, little);
      const end = position + 2 + length;
      if (directory + 2 > end) break;
      const entries = view.getUint16(directory, little);
      for (let i = 0; i < entries; i++) {
        const entry = directory + 2 + i * 12;
        if (entry + 12 > end) break;
        if (view.getUint16(entry, little) === 0x0112) {
          return view.getUint16(entry + 8, little);
        }
      }
      break;
    }
    position += 2 + length;
  }
  return 1;
}

// pdf-lib ignores the EXIF orientation, which phones use to store photos
// sideways, so such a JPEG is drawn upright first.
async function uprightJpeg(buffer) {
  const orientation = jpegOrientation(buffer);
  if (orientation < 2 || orientation > 8) {
    return buffer;
  }
  const bitmap = await createImageBitmap(new Blob([buffer], { type: 'image/jpeg' }), {
    imageOrientation: 'from-image'
  });
  const canvas = document.createElement('canvas');
  canvas.width = bitmap.width;
  canvas.height = bitmap.height;
  canvas.getContext('2d').drawImage(bitmap, 0, 0);
  bitmap.close();
  const blob = await new Promise((resolve) => canvas.toBlob(resolve, 'image/jpeg', 0.95));
  return blob.arrayBuffer();
}

// A side set to 0 follows the aspect ratio of the image, and so does the height
// when the aspect ratio has to be kept.
function scaleImage(img, { rescale: { width, height }, keepAspectRatio }) {
  if (width === 0 && height === 0) {
    return { scaledWidth: img.width, scaledHeight: img.height };
  }
  const ratio = img.height / img.width;
  const scaledWidth = width > 0 ? width : height / ratio;
  const scaledHeight =
    height > 0 && (width === 0 || !keepAspectRatio) ? height : scaledWidth * ratio;

  return { scaledWidth, scaledHeight };
}

// Renders a page on a new canvas, at the requested size if there is one.
async function renderPage(page, config) {
  const { width, height } = config;
  const canvas = document.createElement('canvas');
  // One pixel per point by default, as on the other platforms.
  let viewport = page.getViewport({ scale: 1 });
  let transform = null;

  if (width > 0 || height > 0) {
    // A side set to 0 follows the aspect ratio of the page.
    const original = page.getViewport({ scale: 1 });
    const scale = width > 0 ? width / original.width : height / original.height;
    viewport = page.getViewport({ scale });
    canvas.width = width > 0 ? width : Math.max(1, Math.round(viewport.width));
    canvas.height = height > 0 ? height : Math.max(1, Math.round(viewport.height));
    transform = [canvas.width / viewport.width, 0, 0, canvas.height / viewport.height, 0, 0];
  } else {
    canvas.width = viewport.width;
    canvas.height = viewport.height;
  }

  await page.render({ canvasContext: canvas.getContext('2d'), viewport, transform }).promise;
  return canvas;
}

// Encodes a canvas as PNG, or as JPEG if the format is 'jpg'.
function canvasToUrl(canvas, config) {
  const type = config.format === 'jpg' ? 'image/jpeg' : 'image/png';
  const quality = (config.quality ?? 100) / 100;
  return new Promise((resolve) =>
    canvas.toBlob((blob) => resolve(URL.createObjectURL(blob)), type, quality)
  );
}

async function convertPdfToImages(pdfData, config, maxPages) {
  const pdfjsLib = await loadPdfJs();

  const pdf = await pdfjsLib.getDocument({ url: pdfData }).promise;
  const pageCount = Math.min(pdf.numPages, maxPages ?? pdf.numPages);
  const imageUrls = [];

  // Convert each page into image
  for (let pageNum = 1; pageNum <= pageCount; pageNum++) {
    const page = await pdf.getPage(pageNum);

    const canvas = await renderPage(page, config);
    imageUrls.push(await canvasToUrl(canvas, config));
  }

  return imageUrls;
}

async function pdfToImage(pdfFile, config, maxPages) {
  const pdfjsLib = await loadPdfJs();
  const pdf = await pdfjsLib.getDocument({ url: pdfFile }).promise;
  const numPages = Math.min(pdf.numPages, maxPages ?? pdf.numPages);

  const pageImages = [];
  let totalWidth = 0;
  let totalHeight = 0;

  // Render each page on a temporary canvas
  for (let i = 1; i <= numPages; i++) {
    const page = await pdf.getPage(i);
    const canvas = await renderPage(page, config);

    pageImages.push(canvas);
    totalWidth = Math.max(totalWidth, canvas.width); // We used the largest width
    totalHeight += canvas.height; // Add up the heights
  }

  // Create a new canvas to join all the pages.
  const finalCanvas = document.createElement('canvas');
  finalCanvas.width = totalWidth;
  finalCanvas.height = totalHeight;
  const finalContext = finalCanvas.getContext('2d');

  // Draw each image in the correct position
  let yOffset = 0;
  for (const img of pageImages) {
    finalContext.drawImage(img, 0, yOffset);
    yOffset += img.height;
  }

  return [await canvasToUrl(finalCanvas, config)];
}