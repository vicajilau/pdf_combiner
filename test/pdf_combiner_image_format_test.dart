import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_combiner/pdf_combiner.dart';

void main() {
  group('ImageFormat', () {
    test('png is lossless and the default of ImageFromPdfConfig', () {
      const config = ImageFromPdfConfig();

      expect(config.format.extension, 'png');
      expect(config.format.isJpeg, isFalse);
      expect(config.format.quality, 100);
    });

    test('jpeg has a default quality of 80', () {
      expect(const ImageFormat.jpeg().extension, 'jpg');
      expect(const ImageFormat.jpeg().quality, 80);
      expect(const ImageFormat.jpeg(quality: 30).quality, 30);
    });

    test('jpeg rejects a quality out of range', () {
      expect(() => ImageFormat.jpeg(quality: 0), throwsAssertionError);
      expect(() => ImageFormat.jpeg(quality: 101), throwsAssertionError);
    });
  });
}
