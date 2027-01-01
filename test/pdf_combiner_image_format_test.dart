import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_combiner/pdf_combiner.dart';

void main() {
  group('ImageFormat', () {
    test('png is lossless and the default of ImageFromPdfConfig', () {
      const format = ImageFromPdfConfig();

      expect(format.format.extension, 'png');
      expect(format.format.isJpeg, isFalse);
      expect(format.format.compression, ImageCompression.none);
    });

    test('jpeg uses low compression unless told otherwise', () {
      expect(const ImageFormat.jpeg().extension, 'jpg');
      expect(const ImageFormat.jpeg().compression, ImageCompression.low);
      expect(
        const ImageFormat.jpeg(compression: ImageCompression.high).compression,
        ImageCompression.high,
      );
    });
  });
}
