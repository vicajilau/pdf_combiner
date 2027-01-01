import 'image_compression.dart';

/// The format of the images created from a PDF.
class ImageFormat {
  /// How much a JPEG image is compressed. Always [ImageCompression.none] for
  /// PNG, which is lossless.
  final ImageCompression compression;

  /// Whether the images are JPEG files instead of PNG files.
  final bool isJpeg;

  /// Lossless `.png` files.
  const ImageFormat.png() : compression = ImageCompression.none, isJpeg = false;

  /// Lighter, lossy `.jpg` files. The higher the [compression], the smaller the
  /// file and the lower its quality.
  const ImageFormat.jpeg({this.compression = ImageCompression.low})
    : isJpeg = true;

  /// The extension of the files, without the dot.
  String get extension => isJpeg ? 'jpg' : 'png';
}
