import 'dart:io';
import 'dart:typed_data';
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

    testWidgets('Test rendering a rotated page', (tester) async {
      final helper = TestFileHelper([]);
      await helper.prepareInputFiles();
      final outputPath = await helper.getOutputFilePath();

      final result = await PdfCombiner.createImagesFromPDF(
        input: MergeInput.bytes(
          _buildPdf([(width: 200, height: 100, rotation: 90, black: false)]),
        ),
        outputDirPath: outputPath,
        config: const ImageFromPdfConfig(
          rescale: ImageScale(width: 100, height: 0),
        ),
      );
      final image = await _decodeImage(result.single);

      expect(image.width, 100);
      expect(image.height, closeTo(200, 2));
    }, timeout: Timeout.none);

    testWidgets('Test the pages of a single image keep their order', (
      tester,
    ) async {
      final helper = TestFileHelper([]);
      await helper.prepareInputFiles();
      final outputPath = await helper.getOutputFilePath();

      final result = await PdfCombiner.createImagesFromPDF(
        input: MergeInput.bytes(
          _buildPdf([
            (width: 100, height: 100, rotation: 0, black: true),
            (width: 100, height: 100, rotation: 0, black: false),
          ]),
        ),
        outputDirPath: outputPath,
        config: const ImageFromPdfConfig(
          rescale: ImageScale(width: 100, height: 0),
          createOneImage: true,
        ),
      );
      final image = await _decodeImage(result.single);
      final pixels = (await image.toByteData())!;
      int redAt(int x, int y) => pixels.getUint8((y * image.width + x) * 4);

      expect(image.height, 200);
      expect(redAt(50, 50), lessThan(60));
      expect(redAt(50, 150), greaterThan(200));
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

  group('Platform Integration Tests', () {
    testWidgets('Test a photo stored sideways is placed upright', (
      tester,
    ) async {
      final helper = TestFileHelper([]);
      await helper.prepareInputFiles();
      final outputPath = await helper.getOutputFilePath();

      // A JPEG of 100x200 with the top half black.
      final images = await PdfCombiner.createImagesFromPDF(
        input: MergeInput.bytes(
          _buildPdf([
            (width: 100, height: 100, rotation: 0, black: true),
            (width: 100, height: 100, rotation: 0, black: false),
          ]),
        ),
        outputDirPath: outputPath,
        config: const ImageFromPdfConfig(
          rescale: ImageScale(width: 100, height: 0),
          format: ImageFormat.jpeg(),
          createOneImage: true,
        ),
      );
      // Turning it 90 degrees clockwise puts the black half on the right.
      final photo = _withOrientation(
        await File(images.single).readAsBytes(),
        6,
      );

      final pdf = await PdfCombiner.createPDFFromMultipleImages(
        inputs: [MergeInput.bytes(photo)],
        outputPath: '$outputPath/upright.pdf',
      );
      final rendered = await PdfCombiner.createImagesFromPDF(
        input: MergeInput.path(pdf),
        outputDirPath: outputPath,
        config: const ImageFromPdfConfig(
          rescale: ImageScale(width: 200, height: 0),
        ),
      );
      final image = await _decodeImage(rendered.single);
      final pixels = (await image.toByteData())!;
      int redAt(int x, int y) => pixels.getUint8((y * image.width + x) * 4);

      expect(image.height, closeTo(100, 2));
      expect(redAt(50, 50), greaterThan(200));
      expect(redAt(150, 50), lessThan(60));
    }, timeout: Timeout.none);

    testWidgets('Test paths with non-ASCII characters', (tester) async {
      final helper = TestFileHelper([
        'assets/document_1.pdf',
        'assets/image_1.jpeg',
      ]);
      final inputPaths = await helper.prepareInputFiles();
      final folder = await Directory(
        '${await helper.getOutputFilePath()}/José ñandú 中文',
      ).create(recursive: true);
      final pdf = await File(inputPaths[0]).copy('${folder.path}/canción.pdf');
      final photo = await File(inputPaths[1]).copy('${folder.path}/año.jpeg');

      final fromImage = await PdfCombiner.createPDFFromMultipleImages(
        inputs: [MergeInput.path(photo.path)],
        outputPath: '${folder.path}/imágenes.pdf',
      );
      final merged = await PdfCombiner.mergeMultiplePDFs(
        inputs: [MergeInput.path(pdf.path), MergeInput.path(fromImage)],
        outputPath: '${folder.path}/unión.pdf',
      );
      final images = await PdfCombiner.createImagesFromPDF(
        input: MergeInput.path(merged),
        outputDirPath: folder.path,
        config: const ImageFromPdfConfig(maxPages: 1),
      );

      expect(await File(merged).length(), greaterThan(0));
      expect(await File(images.single).length(), greaterThan(0));
    }, timeout: Timeout.none);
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

Future<ui.Image> _decodeImage(String path) async {
  final codec = await ui.instantiateImageCodec(await File(path).readAsBytes());
  return (await codec.getNextFrame()).image;
}

/// Adds an EXIF segment with the orientation to a JPEG.
Uint8List _withOrientation(Uint8List jpeg, int orientation) {
  final segment = [
    ...[0xFF, 0xE1, 0, 34, ...'Exif'.codeUnits, 0, 0],
    // Little endian TIFF header and a directory with the orientation.
    ...[0x49, 0x49, 42, 0, 8, 0, 0, 0, 1, 0],
    ...[0x12, 0x01, 3, 0, 1, 0, 0, 0, orientation, 0, 0, 0],
    ...[0, 0, 0, 0],
  ];
  return Uint8List.fromList([
    ...jpeg.sublist(0, 2),
    ...segment,
    ...jpeg.sublist(2),
  ]);
}

/// Builds a PDF with the given pages, each one blank or filled in black.
Uint8List _buildPdf(
  List<({int width, int height, int rotation, bool black})> pages,
) {
  final kids = [for (var i = 0; i < pages.length; i++) '${3 + i * 2} 0 R'];
  final objects = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [${kids.join(' ')}] /Count ${pages.length} >>',
  ];
  for (final (i, page) in pages.indexed) {
    final content = page.black
        ? '0 0 0 rg 0 0 ${page.width} ${page.height} re f'
        : '';
    objects.add(
      '<< /Type /Page /Parent 2 0 R '
      '/MediaBox [0 0 ${page.width} ${page.height}] '
      '/Rotate ${page.rotation} /Contents ${4 + i * 2} 0 R >>',
    );
    objects.add('<< /Length ${content.length} >>\nstream\n$content\nendstream');
  }

  final pdf = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[];
  for (final (i, object) in objects.indexed) {
    offsets.add(pdf.length);
    pdf.write('${i + 1} 0 obj\n$object\nendobj\n');
  }
  final xref = pdf.length;
  pdf.write('xref\n0 ${objects.length + 1}\n0000000000 65535 f \n');
  for (final offset in offsets) {
    pdf.write('${offset.toString().padLeft(10, '0')} 00000 n \n');
  }
  pdf.write('trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\n');
  pdf.write('startxref\n$xref\n%%EOF\n');
  return Uint8List.fromList(pdf.toString().codeUnits);
}
