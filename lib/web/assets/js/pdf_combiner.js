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
    try {
      // Download blob content
      const response = await fetch(blobUrl);
      if (!response.ok) {
        throw new Error(`Error downloading the blob from the URL: ${blobUrl}`);
      }
      const pdfBytes = await response.arrayBuffer();

      // load pdf and copy pages
      const pdf = await PDFDocument.load(pdfBytes);
      const copiedPages = await mergedPdf.copyPages(pdf, pdf.getPageIndices());
      copiedPages.forEach((page) => mergedPdf.addPage(page));
    } catch (error) {
      console.error(`Error processing blob ${blobUrl}:`, error);
    }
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
        image = await pdfDoc.embedJpg(arrayBuffer);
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

    // Get image dimensions
    let imageScaled;
    let page;

    if (config.rescale.width !== 0 && config.rescale.height !== 0) {
      const dimensions = scaleImage(image, config.rescale.width);
      imageScaled = {
        scaledWidth: dimensions.scaledWidth,
        scaledHeight: dimensions.scaledHeight
      };
      page = pdfDoc.addPage([imageScaled.scaledWidth, imageScaled.scaledHeight]);
    } else {
      imageScaled = {
        scaledWidth: image.width,
        scaledHeight: image.height
      };
      page = pdfDoc.addPage([image.width, image.height]);
    }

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

function scaleImage(img, targetWidth) {
  const scaleFactor = targetWidth / img.width;
  const scaledWidth = targetWidth;
  const scaledHeight = img.height * scaleFactor;

  return { scaledWidth, scaledHeight };
}

// Renders a page on a new canvas, at the requested size if there is one.
async function renderPage(page, config) {
  const { width, height } = config;
  const canvas = document.createElement('canvas');
  let viewport = page.getViewport({ scale: 2 });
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
  const quality = (100 - (config.compression ?? 0)) / 100;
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