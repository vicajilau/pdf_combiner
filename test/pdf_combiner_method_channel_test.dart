import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_combiner/models/image_compression.dart';
import 'package:pdf_combiner/models/image_format.dart';
import 'package:pdf_combiner/communication/pdf_combiner_method_channel.dart';
import 'package:pdf_combiner/models/image_from_pdf_config.dart';
import 'package:pdf_combiner/models/image_scale.dart';
import 'package:pdf_combiner/models/merge_input.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MethodChannelPdfCombiner platform;
  const MethodChannel testChannel = MethodChannel('pdf_combiner');

  setUp(() {
    platform = MethodChannelPdfCombiner();
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(testChannel, null);
  });

  test('mergeMultiplePDFs calls method channel correctly', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(testChannel, (MethodCall methodCall) async {
          if (methodCall.method == 'mergeMultiplePDF') {
            expect(methodCall.arguments, {
              'paths': ['file1.pdf', 'file2.pdf'],
              'outputDirPath': '/output/path',
            });
            return 'merged.pdf';
          }
          return null;
        });

    final result = await platform.mergeMultiplePDFs(
      inputs: [MergeInput.path('file1.pdf'), MergeInput.path('file2.pdf')],
      outputPath: '/output/path',
    );

    expect(result, 'merged.pdf');
  });

  test('createPDFFromMultipleImages calls method channel correctly', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(testChannel, (MethodCall methodCall) async {
          if (methodCall.method == 'createPDFFromMultipleImage') {
            expect(methodCall.arguments, {
              'paths': ['image1.jpg', 'image2.png'],
              'outputDirPath': '/output/path',
              'height': 0,
              'width': 0,
              'keepAspectRatio': true,
            });
            return 'created.pdf';
          }
          return null;
        });

    final result = await platform.createPDFFromMultipleImages(
      inputs: [MergeInput.path('image1.jpg'), MergeInput.path('image2.png')],
      outputPath: '/output/path',
    );

    expect(result, 'created.pdf');
  });

  test('createImageFromPDF calls method channel correctly', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(testChannel, (MethodCall methodCall) async {
          if (methodCall.method == 'createImageFromPDF') {
            expect(methodCall.arguments, {
              'path': 'file.pdf',
              'outputDirPath': '/output/path',
              'height': 400,
              'width': 400,
              'format': 'jpg',
              'compression': 60,
              'createOneImage': false,
              'maxPages': 1,
            });
            return ['image1.png', 'image2.png'];
          }
          return null;
        });

    final result = await platform.createImageFromPDF(
      input: MergeInput.path('file.pdf'),
      outputPath: '/output/path',
      config: ImageFromPdfConfig(
        rescale: ImageScale(width: 400, height: 400),
        createOneImage: false,
        maxPages: 1,
        format: ImageFormat.jpeg(compression: ImageCompression.medium),
      ),
    );

    expect(result, ['image1.png', 'image2.png']);
  });
}
