import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_combiner/communication/pdf_combiner_platform_interface.dart';
import 'package:pdf_combiner/pdf_combiner.dart';
import 'package:pdf_combiner/utils/document_utils.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

void main() {
  const pdfPath = 'example/assets/document_1.pdf';
  const imagePath = 'example/assets/image_1.jpeg';

  /// Every public method, with inputs that reach the platform implementation.
  final operations = <String, Future<Object> Function()>{
    'generatePDFFromDocuments': () => PdfCombiner.generatePDFFromDocuments(
      inputs: [MergeInput.path(pdfPath)],
      outputPath: 'output.pdf',
    ),
    'mergeMultiplePDFs': () => PdfCombiner.mergeMultiplePDFs(
      inputs: [MergeInput.path(pdfPath)],
      outputPath: 'output.pdf',
    ),
    'createPDFFromMultipleImages': () =>
        PdfCombiner.createPDFFromMultipleImages(
          inputs: [MergeInput.path(imagePath)],
          outputPath: 'output.pdf',
        ),
    'createImagesFromPDF': () => PdfCombiner.createImagesFromPDF(
      input: MergeInput.path(pdfPath),
      outputDirPath: 'output',
    ),
  };

  Matcher throwsWrapped(String message, Object cause) => throwsA(
    isA<PdfCombinerException>()
        .having((e) => e.message, 'message', message)
        .having((e) => e.cause, 'cause', same(cause)),
  );

  for (final MapEntry(key: name, value: operation) in operations.entries) {
    group(name, () {
      test('wraps a PlatformException keeping its message', () async {
        final error = PlatformException(code: 'MERGE_ERROR', message: 'boom');
        PdfCombinerPlatform.instance = _ThrowingPlatform(error);

        await expectLater(operation(), throwsWrapped('boom', error));
      });

      test('uses the code of a PlatformException without message', () async {
        final error = PlatformException(code: 'MERGE_ERROR');
        PdfCombinerPlatform.instance = _ThrowingPlatform(error);

        await expectLater(operation(), throwsWrapped('MERGE_ERROR', error));
      });

      test('wraps any other error', () async {
        final error = StateError('broken');
        PdfCombinerPlatform.instance = _ThrowingPlatform(error);

        await expectLater(operation(), throwsWrapped('$error', error));
      });

      test('does not wrap a PdfCombinerException twice', () async {
        final error = PdfCombinerException('already wrapped');
        PdfCombinerPlatform.instance = _ThrowingPlatform(error);

        await expectLater(operation(), throwsA(same(error)));
      });
    });
  }

  test('wraps the error of reading a file that does not exist', () async {
    await expectLater(
      PdfCombiner.generatePDFFromDocuments(
        inputs: [MergeInput.path('missing.pdf')],
        outputPath: 'output.pdf',
      ),
      throwsA(isA<PdfCombinerException>()),
    );
  });

  test('generatePDFFromDocuments removes its temporary files when the merge '
      'fails', () async {
    final previousTempPath = DocumentUtils.getTemporalFolderPath();
    final tempDir = Directory.systemTemp.createTempSync('pdf_combiner_test');
    DocumentUtils.setTemporalFolderPath(tempDir.path);
    addTearDown(() {
      DocumentUtils.setTemporalFolderPath(previousTempPath);
      tempDir.deleteSync(recursive: true);
    });
    PdfCombinerPlatform.instance = _FailingMergePlatform();

    await expectLater(
      PdfCombiner.generatePDFFromDocuments(
        inputs: [MergeInput.path(imagePath)],
        outputPath: 'output.pdf',
      ),
      throwsA(isA<PdfCombinerException>()),
    );

    expect(tempDir.listSync(), isEmpty);
  });

  test('PdfCombinerException describes itself', () {
    expect('${PdfCombinerException('boom')}', 'PdfCombinerException: boom');
  });
}

class _ThrowingPlatform
    with MockPlatformInterfaceMixin
    implements PdfCombinerPlatform {
  _ThrowingPlatform(this.error);

  final Object error;

  @override
  Future<String?> mergeMultiplePDFs({
    required List<MergeInput> inputs,
    required String outputPath,
  }) async => throw error;

  @override
  Future<String?> createPDFFromMultipleImages({
    required List<MergeInput> inputs,
    required String outputPath,
    PdfFromMultipleImageConfig config = const PdfFromMultipleImageConfig(),
  }) async => throw error;

  @override
  Future<List<String>?> createImagesFromPDF({
    required MergeInput input,
    required String outputPath,
    ImageFromPdfConfig config = const ImageFromPdfConfig(),
  }) async => throw error;
}

/// Creates the intermediate PDFs and then fails to merge them.
class _FailingMergePlatform extends _ThrowingPlatform {
  _FailingMergePlatform() : super(PlatformException(code: 'MERGE_ERROR'));

  @override
  Future<String?> createPDFFromMultipleImages({
    required List<MergeInput> inputs,
    required String outputPath,
    PdfFromMultipleImageConfig config = const PdfFromMultipleImageConfig(),
  }) async {
    File(outputPath).writeAsStringSync('%PDF-1.4');
    return outputPath;
  }
}
