import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_combiner/pdf_combiner.dart';
import 'package:pdf_combiner/utils/document_utils.dart';

void main() {
  late String previousTempPath;
  late Directory tempDir;

  setUp(() {
    previousTempPath = DocumentUtils.getTemporalFolderPath();
    tempDir = Directory.systemTemp.createTempSync('pdf_combiner_test');
    DocumentUtils.setTemporalFolderPath(tempDir.path);
  });

  tearDown(() {
    DocumentUtils.setTemporalFolderPath(previousTempPath);
    tempDir.deleteSync(recursive: true);
  });

  test('inputs prepared at the same time get their own file', () async {
    final paths = await Future.wait([
      for (var i = 0; i < 500; i++)
        DocumentUtils.prepareInput(
          MergeInput.bytes(Uint8List.fromList('%PDF-$i'.codeUnits)),
        ),
    ]);

    expect(paths.toSet(), hasLength(500));
    expect(File(paths[123]).readAsStringSync(), '%PDF-123');
  });

  test('detects the type of a file larger than its header', () async {
    final file = File('${tempDir.path}/large.bin')
      ..writeAsBytesSync([...'%PDF-1.4'.codeUnits, ...Uint8List(100000)]);

    expect(await DocumentUtils.isPDF(MergeInput.path(file.path)), isTrue);
    expect(await DocumentUtils.isImage(MergeInput.path(file.path)), isFalse);
  });

  test('an empty file is neither a PDF nor an image', () async {
    final file = File('${tempDir.path}/empty.pdf')..createSync();

    expect(await DocumentUtils.isPDF(MergeInput.path(file.path)), isFalse);
    expect(await DocumentUtils.isImage(MergeInput.path(file.path)), isFalse);
  });
}
