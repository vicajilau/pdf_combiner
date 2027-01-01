/// The format of the images created from a PDF.
class ImageFormat {
  /// The quality of a JPEG image, from 1 to 100. Always 100 for PNG, which is
  /// lossless.
  final int quality;

  /// Whether the images are JPEG files instead of PNG files.
  final bool isJpeg;

  /// Lossless `.png` files.
  const ImageFormat.png() : quality = 100, isJpeg = false;

  /// Lighter, lossy `.jpg` files. The lower the [quality], the smaller the file.
  const ImageFormat.jpeg({this.quality = 80})
    : assert(
        quality >= 1 && quality <= 100,
        'quality must be between 1 and 100.',
      ),
      isJpeg = true;

  /// The extension of the files, without the dot.
  String get extension => isJpeg ? 'jpg' : 'png';
}
