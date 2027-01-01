package com.victorcarreras.pdf_combiner.subclasses

import android.graphics.*
import android.graphics.pdf.PdfDocument
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import androidx.core.graphics.scale

class ImageScale(
    val maxWidth: Int,
    val maxHeight: Int,
)

class PdfFromMultipleImageConfig(val rescale: ImageScale, val keepAspectRatio: Boolean)


class CreatePDFFromMultipleImage(private val result: MethodChannel.Result) {

    private val scope = CoroutineScope(Dispatchers.Main)

    fun create(
        inputPaths: List<String>,
        outputPath: String,
        config: PdfFromMultipleImageConfig,
    ) {
        scope.launch {
            try {
                val finalPath = withContext(Dispatchers.IO) {
                    val file = File(outputPath)
                    val pdfDocument = PdfDocument()
                    val width = config.rescale.maxWidth
                    val height = config.rescale.maxHeight
                    
                    try {
                        for ((index, item) in inputPaths.withIndex()) {
                            val bitmap: Bitmap? = if (width == 0 && height == 0) {
                                BitmapFactory.decodeFile(item)
                            } else {
                                rescaleImage(item, width, height, config.keepAspectRatio)
                            }
                            // An image that cannot be read fails the whole document
                            // instead of being left out of it.
                            if (bitmap == null) {
                                throw IOException("Failed to load image: $item")
                            }

                            val pageInfo = PdfDocument.PageInfo.Builder(
                                bitmap.width,
                                bitmap.height,
                                index + 1
                            ).create()
                            val page = pdfDocument.startPage(pageInfo)
                            val canvas = page.canvas
                            canvas.drawBitmap(bitmap, 0f, 0f, null)
                            pdfDocument.finishPage(page)
                            bitmap.recycle()
                        }
                        // Opened last, so a failure does not leave a broken file.
                        FileOutputStream(file).use { pdfDocument.writeTo(it) }
                    } finally {
                        pdfDocument.close()
                    }
                    outputPath
                }
                result.success(finalPath)
            } catch (e: Exception) {
                result.error("PDF_CREATION_ERROR", e.message, null)
            }
        }
    }

    private fun rescaleImage(
        imagePath: String,
        width: Int,
        height: Int,
        keepAspectRatio: Boolean
    ): Bitmap? {
        val originalBitmap = BitmapFactory.decodeFile(imagePath) ?: return null

        // A side set to 0 follows the aspect ratio of the image, and so does the
        // height when the aspect ratio has to be kept.
        val ratio = originalBitmap.height.toFloat() / originalBitmap.width
        val targetWidth = if (width > 0) width else (height / ratio).toInt().coerceAtLeast(1)
        val targetHeight = if (height > 0 && (width == 0 || !keepAspectRatio)) {
            height
        } else {
            (targetWidth * ratio).toInt().coerceAtLeast(1)
        }
        val scaledBitmap = originalBitmap.scale(targetWidth, targetHeight)
        if (scaledBitmap != originalBitmap) {
            originalBitmap.recycle()
        }
        return scaledBitmap
    }
}
