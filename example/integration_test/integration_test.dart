import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_combiner/pdf_combiner.dart';

import 'test_file_helper.dart';

/// Integration tests for the pdf_combiner package.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await TestFileHelper.init();
  });

  group('createImagesFromPDF Integration Tests', () {
    testWidgets('Test creating images from PDF file', (tester) async {
      final helper = TestFileHelper(['assets/document_1.pdf']);
      final inputPaths = await helper.prepareInputFiles();
      final outputPath = await helper.getOutputFilePath();

      final result = await PdfCombiner.createImagesFromPDF(
        input: MergeInput.path(inputPaths[0]),
        outputDirPath: outputPath,
      );

      expect(result, ['${TestFileHelper.basePath}/image_1.png']);
    }, timeout: Timeout.none);

    testWidgets('Test creating only the first page with maxPages', (
      tester,
    ) async {
      final helper = TestFileHelper([
        'assets/document_1.pdf',
        'assets/document_2.pdf',
      ]);
      final inputPaths = await helper.prepareInputFiles();
      final mergedPath = await helper.getOutputFilePath('merged_output.pdf');
      await PdfCombiner.mergeMultiplePDFs(
        inputs: inputPaths.map(MergeInput.path).toList(),
        outputPath: mergedPath,
      );

      final result = await PdfCombiner.createImagesFromPDF(
        input: MergeInput.path(mergedPath),
        outputDirPath: await helper.getOutputFilePath(),
        config: const ImageFromPdfConfig(maxPages: 1),
      );

      expect(result, ['${TestFileHelper.basePath}/image_1.png']);
    }, timeout: Timeout.none);

    testWidgets('Test rescaling by width keeps the page aspect ratio', (
      tester,
    ) async {
      final helper = TestFileHelper(['assets/document_1.pdf']);
      final inputPaths = await helper.prepareInputFiles();
      final outputPath = await helper.getOutputFilePath();

      Future<ui.Image> render(ImageScale rescale) async {
        final result = await PdfCombiner.createImagesFromPDF(
          input: MergeInput.path(inputPaths[0]),
          outputDirPath: outputPath,
          config: ImageFromPdfConfig(rescale: rescale, maxPages: 1),
        );
        final bytes = await File(result.single).readAsBytes();
        final codec = await ui.instantiateImageCodec(bytes);
        return (await codec.getNextFrame()).image;
      }

      final original = await render(ImageScale.original);
      final aspectRatio = original.height / original.width;
      final scaled = await render(const ImageScale(width: 200, height: 0));

      expect(scaled.width, 200);
      expect(scaled.height, closeTo(200 * aspectRatio, 2));
    }, timeout: Timeout.none);

    testWidgets('Test creating JPEG images with a given quality', (
      tester,
    ) async {
      final helper = TestFileHelper(['assets/document_1.pdf']);
      final inputPaths = await helper.prepareInputFiles();
      final outputPath = await helper.getOutputFilePath();

      Future<List<int>> render(int quality) async {
        final result = await PdfCombiner.createImagesFromPDF(
          input: MergeInput.path(inputPaths[0]),
          outputDirPath: outputPath,
          config: ImageFromPdfConfig(
            format: ImageFormat.jpeg(quality: quality),
            maxPages: 1,
          ),
        );
        expect(result, ['${TestFileHelper.basePath}/image_1.jpg']);
        return File(result.single).readAsBytes();
      }

      final best = await render(100);
      final smallest = await render(10);

      // Every JPEG file starts with these two bytes.
      expect(smallest.take(2), [0xFF, 0xD8]);
      expect(smallest.length, lessThan(best.length));
    }, timeout: Timeout.none);

    testWidgets('Test creating with non-existing file', (tester) async {
      final helper = TestFileHelper([]);
      final inputPaths = await helper.prepareInputFiles();
      inputPaths.add('${TestFileHelper.basePath}/assets/non_existing.pdf');
      final outputPath = await helper.getOutputFilePath("");

      await expectLater(
        () => PdfCombiner.createImagesFromPDF(
          input: MergeInput.path(inputPaths[0]),
          outputDirPath: outputPath,
        ),
        throwsA(
          isA<PdfCombinerException>().having(
            (e) => e.message,
            'message',
            anyOf(
              contains('does not exist'),
              contains('PathNotFoundException'),
            ),
          ),
        ),
      );
    }, timeout: Timeout.none);

    testWidgets('Test creating with non-supported file', (tester) async {
      final helper = TestFileHelper(['assets/image_1.jpeg']);
      final inputPaths = await helper.prepareInputFiles();
      final outputPath = await helper.getOutputFilePath('merged_output.pdf');

      await expectLater(
        () => PdfCombiner.createImagesFromPDF(
          input: MergeInput.path(inputPaths[0]),
          outputDirPath: outputPath,
        ),
        throwsA(
          isA<PdfCombinerException>().having(
            (e) => e.message,
            'message',
            anyOf(
              contains('does not exist'),
              contains('PathNotFoundException'),
            ),
          ),
        ),
      );
    }, timeout: Timeout.none);

    testWidgets('Test creating only one image from a PDF', (tester) async {
      final helper = TestFileHelper(['assets/document_1.pdf']);
      final inputPaths = await helper.prepareInputFiles();
      final outputPath = await helper.getOutputFilePath();

      final result = await PdfCombiner.createImagesFromPDF(
        input: MergeInput.path(inputPaths[0]),
        outputDirPath: outputPath,
      );

      expect(result.length, 1);
      expect(result, ['${TestFileHelper.basePath}/image_1.png']);
    }, timeout: Timeout.none);

    testWidgets('Test creating four images from a PDF', (tester) async {
      final helper = TestFileHelper(['assets/document_3.pdf']);
      final inputPaths = await helper.prepareInputFiles();
      final outputPath = await helper.getOutputFilePath();

      final result = await PdfCombiner.createImagesFromPDF(
        input: MergeInput.path(inputPaths[0]),
        outputDirPath: outputPath,
        config: const ImageFromPdfConfig(createOneImage: false),
      );

      expect(result.length, 4);
    }, timeout: Timeout.none);
  });

  group('createPDFFromMultipleImages Integration Tests', () {
    testWidgets('Test creating pdf from two images', (tester) async {
      final helper = TestFileHelper([
        'assets/image_1.jpeg',
        'assets/image_2.png',
      ]);
      final inputPaths = await helper.prepareInputFiles();
      final outputPath = await helper.getOutputFilePath('merged_output.pdf');

      final result = await PdfCombiner.createPDFFromMultipleImages(
        inputs: inputPaths.map((p) => MergeInput.path(p)).toList(),
        outputPath: outputPath,
      );

      expect(result, '${TestFileHelper.basePath}/merged_output.pdf');
    }, timeout: Timeout.none);

    testWidgets('Test creating pdf with empty list', (tester) async {
      await expectLater(
        () => PdfCombiner.createPDFFromMultipleImages(
          inputs: [],
          outputPath: '${TestFileHelper.basePath}/assets/merged_output.pdf',
        ),
        throwsA(
          isA<PdfCombinerException>().having(
            (e) => e.message,
            'message',
            contains('The parameter (inputPaths) cannot be empty'),
          ),
        ),
      );
    }, timeout: Timeout.none);

    testWidgets('Test creating pdf with non-existing file', (tester) async {
      final helper = TestFileHelper([]);
      final inputPaths = await helper.prepareInputFiles();
      inputPaths.add('${TestFileHelper.basePath}/assets/non_existing.jpg');
      final outputPath = await helper.getOutputFilePath('merged_output.pdf');

      await expectLater(
        () => PdfCombiner.createPDFFromMultipleImages(
          inputs: inputPaths.map((p) => MergeInput.path(p)).toList(),
          outputPath: outputPath,
        ),
        throwsA(
          isA<PdfCombinerException>().having(
            (e) => e.message,
            'message',
            anyOf(
              contains('does not exist'),
              contains('PathNotFoundException'),
            ),
          ),
        ),
      );
    }, timeout: Timeout.none);

    testWidgets('Test creating pdf with non-supported file', (tester) async {
      final helper = TestFileHelper([
        'assets/document_1.pdf',
        'assets/image_1.jpeg',
      ]);
      final inputPaths = await helper.prepareInputFiles();
      final outputPath = await helper.getOutputFilePath('merged_output.pdf');

      await expectLater(
        () => PdfCombiner.createPDFFromMultipleImages(
          inputs: inputPaths.map((p) => MergeInput.path(p)).toList(),
          outputPath: outputPath,
        ),
        throwsA(
          isA<PdfCombinerException>().having(
            (e) => e.message,
            'message',
            anyOf(
              contains('does not exist'),
              contains('PathNotFoundException'),
            ),
          ),
        ),
      );
    }, timeout: Timeout.none);
  });

  group('createPDFFromMultipleImages HEIC Integration Tests', () {
    testWidgets('createPdfFromMultipleImages parses HEIC', (
      WidgetTester tester,
    ) async {
      final helper = TestFileHelper(['assets/sample.heic']);
      final filePaths = await helper.prepareInputFiles();
      final sampleHeicPath = filePaths.first;

      final outputPath = await helper.getOutputFilePath('output_heic.pdf');

      final outputFile = File(outputPath);
      if (outputFile.existsSync()) {
        outputFile.deleteSync();
      }

      await tester.runAsync(() async {
        await PdfCombiner.createPDFFromMultipleImages(
          inputs: [MergeInput.path(sampleHeicPath)],
          outputPath: outputPath,
        );
      });

      expect(
        outputFile.existsSync(),
        true,
        reason: 'Output PDF should be created',
      );
      expect(outputFile.lengthSync(), greaterThan(0));
    }, timeout: const Timeout(Duration(seconds: 30)));
  });

  group('mergeMultiplePDFs Integration Tests', () {
    testWidgets('Test merging again replaces the previous file', (
      tester,
    ) async {
      final helper = TestFileHelper([
        'assets/document_1.pdf',
        'assets/document_2.pdf',
      ]);
      final inputPaths = await helper.prepareInputFiles();
      final outputPath = await helper.getOutputFilePath('merged_twice.pdf');
      Future<int> merge() async {
        await PdfCombiner.mergeMultiplePDFs(
          inputs: inputPaths.map((p) => MergeInput.path(p)).toList(),
          outputPath: outputPath,
        );
        return File(outputPath).length();
      }

      final size = await merge();

      expect(await merge(), closeTo(size, size * 0.1));
    }, timeout: Timeout.none);

    testWidgets('Test creating a PDF fails if an image is broken', (
      tester,
    ) async {
      final helper = TestFileHelper(['assets/image_1.jpeg']);
      final inputPaths = await helper.prepareInputFiles();
      final broken = File('${TestFileHelper.basePath}/broken.jpg');
      await broken.writeAsBytes([0xFF, 0xD8, 0xFF, 0xE0, 0, 1, 2, 3]);

      await expectLater(
        PdfCombiner.createPDFFromMultipleImages(
          inputs: [
            MergeInput.path(inputPaths[0]),
            MergeInput.path(broken.path),
          ],
          outputPath: await helper.getOutputFilePath('with_broken_image.pdf'),
        ),
        throwsA(isA<PdfCombinerException>()),
      );
    }, timeout: Timeout.none);

    testWidgets('Test merging fails if a document is broken', (tester) async {
      final helper = TestFileHelper(['assets/document_1.pdf']);
      final inputPaths = await helper.prepareInputFiles();
      final broken = File('${TestFileHelper.basePath}/broken.pdf');
      await broken.writeAsString('%PDF-1.4 broken');

      await expectLater(
        PdfCombiner.mergeMultiplePDFs(
          inputs: [
            MergeInput.path(inputPaths[0]),
            MergeInput.path(broken.path),
          ],
          outputPath: await helper.getOutputFilePath('merged_output.pdf'),
        ),
        throwsA(isA<PdfCombinerException>()),
      );
    }, timeout: Timeout.none);

    testWidgets('Test merging two PDFs', (tester) async {
      final helper = TestFileHelper([
        'assets/document_1.pdf',
        'assets/document_2.pdf',
      ]);
      final inputPaths = await helper.prepareInputFiles();
      final outputPath = await helper.getOutputFilePath('merged_output.pdf');

      final result = await PdfCombiner.mergeMultiplePDFs(
        inputs: inputPaths.map((p) => MergeInput.path(p)).toList(),
        outputPath: outputPath,
      );

      expect(result, '${TestFileHelper.basePath}/merged_output.pdf');
    }, timeout: Timeout.none);

    testWidgets('Test merging single PDF file', (tester) async {
      final helper = TestFileHelper(['assets/document_1.pdf']);
      final inputPaths = await helper.prepareInputFiles();
      final outputPath = await helper.getOutputFilePath('merged_output.pdf');

      final result = await PdfCombiner.mergeMultiplePDFs(
        inputs: inputPaths.map((p) => MergeInput.path(p)).toList(),
        outputPath: outputPath,
      );

      expect(result, '${TestFileHelper.basePath}/merged_output.pdf');
    }, timeout: Timeout.none);

    testWidgets('Test merging with empty list', (tester) async {
      final helper = TestFileHelper([]);
      final outputPath = await helper.getOutputFilePath('merged_output.pdf');

      await expectLater(
        () => PdfCombiner.mergeMultiplePDFs(inputs: [], outputPath: outputPath),
        throwsA(
          isA<PdfCombinerException>().having(
            (e) => e.message,
            'message',
            contains('The parameter (inputPaths) cannot be empty'),
          ),
        ),
      );
    }, timeout: Timeout.none);

    testWidgets('Test merging with non-existing file', (tester) async {
      final helper = TestFileHelper(['assets/document_1.pdf']);
      final inputPaths = await helper.prepareInputFiles();
      inputPaths.add('${TestFileHelper.basePath}/non_existing.pdf');
      final outputPath = await helper.getOutputFilePath('merged_output.pdf');

      await expectLater(
        () => PdfCombiner.mergeMultiplePDFs(
          inputs: inputPaths.map((p) => MergeInput.path(p)).toList(),
          outputPath: outputPath,
        ),
        throwsA(
          isA<PdfCombinerException>().having(
            (e) => e.message,
            'message',
            anyOf(
              contains('does not exist'),
              contains('PathNotFoundException'),
            ),
          ),
        ),
      );
    }, timeout: Timeout.none);

    testWidgets('Test merging with non-supported file', (tester) async {
      final helper = TestFileHelper([
        'assets/document_1.pdf',
        'assets/image_1.jpeg',
      ]);
      final inputPaths = await helper.prepareInputFiles();
      final outputPath = await helper.getOutputFilePath('merged_output.pdf');

      await expectLater(
        () => PdfCombiner.mergeMultiplePDFs(
          inputs: inputPaths.map((p) => MergeInput.path(p)).toList(),
          outputPath: outputPath,
        ),
        throwsA(
          isA<PdfCombinerException>().having(
            (e) => e.message,
            'message',
            anyOf(
              contains('does not exist'),
              contains('PathNotFoundException'),
            ),
          ),
        ),
      );
    }, timeout: Timeout.none);
  });
}
