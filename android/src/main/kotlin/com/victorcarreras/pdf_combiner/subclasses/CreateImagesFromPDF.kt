package com.victorcarreras.pdf_combiner.subclasses

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileOutputStream
import androidx.core.graphics.createBitmap

class ImageFromPdfConfig(
    val rescale: ImageScale,
    val quality: Int,
    val createOneImage: Boolean,
    val maxPages: Int? = null,
    val format: String = "png"
) {
    val compressFormat: Bitmap.CompressFormat
        get() = if (format == "jpg") Bitmap.CompressFormat.JPEG else Bitmap.CompressFormat.PNG
}

class CreateImagesFromPDF(private val result: MethodChannel.Result) {

    private val scope = CoroutineScope(Dispatchers.Main)

    fun create(
        inputPath: String, outputPath: String, config: ImageFromPdfConfig
    ) {
        scope.launch {
            try {
                val pdfImagesPath = withContext(Dispatchers.Default) {
                    val pathsList: MutableList<String> = mutableListOf()
                    val fileDescriptor = ParcelFileDescriptor.open(
                        File(inputPath),
                        ParcelFileDescriptor.MODE_READ_ONLY
                    )
                    val renderer = PdfRenderer(fileDescriptor)
                    val pdfImages: MutableList<Bitmap> = mutableListOf()

                    try {
                        val pageCount = minOf(
                            renderer.pageCount,
                            config.maxPages ?: renderer.pageCount
                        )
                        for (pageIndex in 0 until pageCount) {
                            val page = renderer.openPage(pageIndex)
                            var targetWidth = config.rescale.maxWidth
                            var targetHeight = config.rescale.maxHeight
                            // A side set to 0 follows the aspect ratio of the page.
                            if (targetWidth == 0 && targetHeight == 0) {
                                targetWidth = page.width
                                targetHeight = page.height
                            } else if (targetHeight == 0) {
                                targetHeight = (targetWidth * page.height / page.width).coerceAtLeast(1)
                            } else if (targetWidth == 0) {
                                targetWidth = (targetHeight * page.width / page.height).coerceAtLeast(1)
                            }
                            // The page is rendered at its final size, as scaling it
                            // afterwards would blur the enlarged ones.
                            val bitmap = createBitmap(targetWidth, targetHeight)
                            // PdfRenderer draws on a transparent background.
                            bitmap.eraseColor(Color.WHITE)
                            page.render(
                                bitmap,
                                null,
                                null,
                                PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY
                            )
                            val imageName = "image_${pageIndex + 1}.${config.format}"

                            withContext(Dispatchers.IO) {
                                val outputFile = File(outputPath, imageName)
                                FileOutputStream(outputFile).use { out ->
                                    bitmap.compress(
                                        config.compressFormat,
                                        config.quality,
                                        out
                                    )
                                    pdfImages.add(bitmap)
                                    pathsList.add(outputFile.absolutePath)
                                }
                                page.close()
                            }
                        }

                        if (config.createOneImage) {
                            val filepath = File(outputPath, "image.${config.format}").absolutePath
                            val mergedBitmap = mergeThemAll(pdfImages)
                            if (mergedBitmap != null) {
                                withContext(Dispatchers.IO) {
                                    FileOutputStream(filepath).use { out ->
                                        mergedBitmap.compress(
                                            config.compressFormat,
                                            config.quality,
                                            out
                                        )
                                    }
                                    pathsList.clear()
                                    pathsList.add(filepath)
                                    mergedBitmap.recycle()
                                }
                            }
                        }
                    } finally {
                        renderer.close()
                        fileDescriptor.close()
                        for (bitmap in pdfImages) {
                            bitmap.recycle()
                        }
                    }
                    pathsList
                }
                result.success(pdfImagesPath)
            } catch (e: Exception) {
                result.error("IMAGE_CREATION_ERROR", e.message, null)
            }
        }
    }

    private fun mergeThemAll(orderImagesList: List<Bitmap>): Bitmap? {
        if (orderImagesList.isEmpty()) return null

        val result = createBitmap(
            orderImagesList.maxOf { it.width },
            orderImagesList.sumOf { it.height }
        )
        result.eraseColor(Color.WHITE)
        val canvas = Canvas(result)
        val paint = Paint()
        var chunkHeightCal = 0
        for (bitmap in orderImagesList) {
            canvas.drawBitmap(bitmap, 0F, chunkHeightCal.toFloat(), paint)
            chunkHeightCal += bitmap.height
        }
        return result
    }
}
