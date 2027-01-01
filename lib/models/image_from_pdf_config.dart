import 'image_format.dart';
import 'image_scale.dart';

/// Configuration for generating images from a PDF.
class ImageFromPdfConfig {
  /// The scale to apply to the images when generating the PDF.
  final ImageScale rescale;

  /// The format of the images, [ImageFormat.png] by default.
  final ImageFormat format;

  /// Indicates whether to create a single image or separate images for each page.
  final bool createOneImage;

  /// The maximum number of pages to render, starting from the first one.
  /// When `null`, all pages are rendered.
  final int? maxPages;

  /// Creates an instance of [ImageFromPdfConfig].
  ///
  /// [rescale] allows specifying a scaling option for the images.
  /// [format] sets the file format of the images, defaulting to [ImageFormat.png].
  /// [createOneImage] determines if a single image should be created or separate images for each page. Default is `false`.
  /// [maxPages] renders only the first pages of the PDF. Default is `null`.
  const ImageFromPdfConfig({
    ImageScale? rescale,
    this.format = const ImageFormat.png(),
    this.createOneImage = false,
    this.maxPages,
  }) : assert(
         maxPages == null || maxPages > 0,
         'maxPages must be greater than 0.',
       ),
       rescale = rescale ?? ImageScale.original;
}
