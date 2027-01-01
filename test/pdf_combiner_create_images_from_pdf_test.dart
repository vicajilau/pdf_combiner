import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_combiner/communication/pdf_combiner_platform_interface.dart';
import 'package:pdf_combiner/pdf_combiner.dart';

import 'mocks/mock_pdf_combiner_platform.dart';
import 'mocks/mock_pdf_combiner_platform_with_error.dart';
import 'mocks/mock_pdf_combiner_platform_with_exception.dart';

void main() {
  group('PdfCombiner Create Images From PDF Unit Tests', () {
    PdfCombiner.isMock = true;

    test('createImagesFromPDF - Error in processing', () async {
      MockPdfCombinerPlatformWithError fakePlatform =
          MockPdfCombinerPlatformWithError();
      PdfCombinerPlatform.instance = fakePlatform;

      expect(
        () => PdfCombiner.createImagesFromPDF(
          input: MergeInput.path('example/assets/document_1.pdf'),
          outputDirPath: 'output/path',
        ),
        throwsA(
          predicate((e) => e is PdfCombinerException && e.message == 'error'),
        ),
      );
    });

    test('createImagesFromPDF - Error inside of array', () async {
      MockPdfCombinerPlatformWithError fakePlatform =
          MockPdfCombinerPlatformWithError();
      PdfCombinerPlatform.instance = fakePlatform;

      expect(
        () => PdfCombiner.createImagesFromPDF(
          input: MergeInput.path('example/assets/document_1.pdf'),
          outputDirPath: 'output/path',
        ),
        throwsA(
          predicate((e) => e is PdfCombinerException && e.message == 'error'),
        ),
      );
    });

    test('createImagesFromPDF - Error with empty response', () async {
      MockPdfCombinerPlatformWithError fakePlatform =
          MockPdfCombinerPlatformWithError();
      PdfCombinerPlatform.instance = fakePlatform;

      expect(
        () => PdfCombiner.createImagesFromPDF(
          input: MergeInput.path('example/assets/document_1.pdf'),
          outputDirPath: 'output/path',
          config: ImageFromPdfConfig(
            rescale: ImageScale(width: 500, height: 200),
          ),
        ),
        throwsA(
          predicate(
            (e) =>
                e is PdfCombinerException && e.message == 'Error in processing',
          ),
        ),
      );
    });

    test('createImagesFromPDF - Mocked Exception', () async {
      MockPdfCombinerPlatformWithException fakePlatform =
          MockPdfCombinerPlatformWithException();
      PdfCombinerPlatform.instance = fakePlatform;

      expect(
        () => PdfCombiner.createImagesFromPDF(
          input: MergeInput.path('example/assets/document_1.pdf'),
          outputDirPath: 'output/path',
        ),
        throwsA(predicate((e) => e is Exception)),
      );
    });

    test('createImagesFromPDF - success generate a single image', () async {
      MockPdfCombinerPlatform fakePlatform = MockPdfCombinerPlatform();
      PdfCombinerPlatform.instance = fakePlatform;

      final outputDirPath = 'output/path';

      final result = await PdfCombiner.createImagesFromPDF(
        input: MergeInput.path('example/assets/document_1.pdf'),
        outputDirPath: outputDirPath,
        config: ImageFromPdfConfig(createOneImage: true),
      );

      expect(result, ['$outputDirPath/image1.png']);
    });

    test('createImagesFromPDF - success generate multiple images', () async {
      MockPdfCombinerPlatform fakePlatform = MockPdfCombinerPlatform();
      PdfCombinerPlatform.instance = fakePlatform;

      final outputDirPath = 'output/path';

      final result = await PdfCombiner.createImagesFromPDF(
        input: MergeInput.path('example/assets/document_1.pdf'),
        outputDirPath: outputDirPath,
      );

      expect(result, [
        '$outputDirPath/image1.png',
        '$outputDirPath/image2.png',
      ]);
    });
  });

  test('createImagesFromPDF rejects a non-positive maxPages', () async {
    await expectLater(
      PdfCombiner.createImagesFromPDF(
        input: MergeInput.path('file.pdf'),
        outputDirPath: '/output/path',
        config: _InvalidMaxPagesConfig(),
      ),
      throwsA(
        isA<PdfCombinerException>().having(
          (e) => e.message,
          'message',
          contains('maxPages'),
        ),
      ),
    );
  });

  test('createImagesFromPDF rejects a quality out of range', () async {
    await expectLater(
      PdfCombiner.createImagesFromPDF(
        input: MergeInput.path('file.pdf'),
        outputDirPath: '/output/path',
        config: _InvalidQualityConfig(),
      ),
      throwsA(
        isA<PdfCombinerException>().having(
          (e) => e.message,
          'message',
          contains('quality'),
        ),
      ),
    );
  });
}

/// Skips the constructor assert, as a release build would.
class _InvalidMaxPagesConfig extends Fake implements ImageFromPdfConfig {
  @override
  int? get maxPages => 0;
}

class _InvalidQualityConfig extends Fake implements ImageFromPdfConfig {
  @override
  int? get maxPages => null;

  @override
  ImageFormat get format => _InvalidFormat();
}

class _InvalidFormat extends Fake implements ImageFormat {
  @override
  int get quality => 0;
}
