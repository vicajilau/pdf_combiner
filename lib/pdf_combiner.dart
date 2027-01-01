import 'dart:async';

import 'package:flutter/services.dart';
import 'package:pdf_combiner/communication/pdf_combiner_platform_interface.dart';
import 'package:pdf_combiner/exception/pdf_combiner_exception.dart';
import 'package:pdf_combiner/models/image_from_pdf_config.dart';
import 'package:pdf_combiner/models/merge_input.dart';
import 'package:pdf_combiner/models/pdf_from_multiple_image_config.dart';
import 'package:pdf_combiner/responses/pdf_combiner_messages.dart';
import 'package:pdf_combiner/utils/document_utils.dart';

export 'package:pdf_combiner/exception/pdf_combiner_exception.dart';
export 'package:pdf_combiner/models/image_format.dart';
export 'package:pdf_combiner/models/image_from_pdf_config.dart';
export 'package:pdf_combiner/models/image_scale.dart';
export 'package:pdf_combiner/models/merge_input.dart';
export 'package:pdf_combiner/models/pdf_from_multiple_image_config.dart';

/// The `PdfCombiner` class provides functionality for combining multiple PDF files.
///
/// It communicates with the platform-specific implementation of the PDF combiner using
/// the `PdfCombinerPlatform` interface. This class exposes a method to combine PDFs
/// and handles errors that may occur during the process.
///
/// Every failure of its methods is thrown as a [PdfCombinerException].
class PdfCombiner {
  /// A boolean flag to indicate whether mocking is enabled.
  /// When set to true, isolates will not be executed, allowing tests to pass
  /// without performing actual PDF merging operations.
  static bool isMock = false;

  /// Combines multiple files into a single PDF. The input files can be either PDFs or images.
  ///
  /// This method takes a list of file paths (`inputPaths`) and an output file path (`outputPath`).
  /// It first verifies that the provided paths are valid and then processes the input files.
  /// - If an input file is an image, it is converted to a temporary PDF.
  /// - If an input file is a PDF, it remains unchanged.
  /// - If an input file is neither a PDF nor an image, the process stops with an error.
  ///
  /// The final result is a merged PDF that includes all the input files.
  ///
  /// ### Parameters:
  /// - [inputs] A list of file paths to be combined into a single PDF.
  /// - [outputPath] The path where the final merged PDF will be saved.
  ///
  /// ### Returns:
  /// - A [String] object containing the output path.
  ///
  /// ### Errors:
  /// - Returns an error if `inputs` is empty.
  /// - Returns an error if `outputPath` is empty.
  /// - Returns an error if any input file is neither a PDF nor an image.
  /// - Returns an error if the image-to-PDF conversion fails.
  /// - Returns an error if the merging process fails.
  static Future<String> generatePDFFromDocuments({
    required List<MergeInput> inputs,
    required String outputPath,
  }) async {
    List<String> temporalPaths = [];
    final List<MergeInput> mutablePaths = List.from(inputs);
    if (inputs.isEmpty) {
      throw (PdfCombinerException(
        PdfCombinerMessages.emptyParameterMessage("inputs"),
      ));
    } else if (outputPath.trim().isEmpty) {
      throw (PdfCombinerException(
        PdfCombinerMessages.emptyParameterMessage("outputPath"),
      ));
    }

    try {
      for (int i = 0; i < inputs.length; i++) {
        final input = inputs[i];
        final isPDF = await DocumentUtils.isPDF(input);
        final isImage = await DocumentUtils.isImage(input);
        final outputPathIsPDF = DocumentUtils.hasPDFExtension(outputPath);
        if (!outputPathIsPDF) {
          throw (PdfCombinerException(
            PdfCombinerMessages.errorMessageInvalidOutputPath(outputPath),
          ));
        } else if (!isPDF && !isImage) {
          throw PdfCombinerException(
            PdfCombinerMessages.errorMessageMixed(input.toString()),
          );
        }
        if (isImage) {
          final response = await PdfCombiner.createPDFFromMultipleImages(
            inputs: [input],
            outputPath:
                '${DocumentUtils.getTemporalFolderPath()}/'
                '${DocumentUtils.temporalFileName('image_page', '.pdf')}',
          );
          temporalPaths.add(response);

          mutablePaths[i] = MergeInput.path(response);
        }
      }
      return await PdfCombiner.mergeMultiplePDFs(
        inputs: mutablePaths,
        outputPath: outputPath,
      );
    } catch (e, stackTrace) {
      Error.throwWithStackTrace(_asPdfCombinerException(e), stackTrace);
    } finally {
      DocumentUtils.removeTemporalFiles(temporalPaths);
    }
  }

  /// Combines multiple PDF files into a single PDF.
  ///
  /// This method takes a list of file paths (`inputs`) representing the PDFs to be combined,
  /// and an `outputPath` where the resulting combined PDF should be saved.
  ///
  /// If the operation is successful, it returns the result from the platform-specific implementation.
  /// If an error occurs, it returns a message describing the error.
  ///
  /// Parameters:
  /// - `inputs`: A list of [MergeInput] representing the paths of the PDF files to be combined.
  /// - `outputPath`: A string representing the directory where the combined PDF should be saved.
  ///
  /// Returns:
  /// - A `Future<String>` representing the result of the operation (either the success message or an error message).
  static Future<String> mergeMultiplePDFs({
    required List<MergeInput> inputs,
    required String outputPath,
  }) async {
    if (inputs.isEmpty) {
      throw PdfCombinerException(
        PdfCombinerMessages.emptyParameterMessage("inputPaths"),
      );
    } else {
      final temporalFilePaths = <String>[];
      try {
        bool success = true;
        String? failedInputStr;

        for (MergeInput input in inputs) {
          success = await DocumentUtils.isPDF(input);
          if (!success) {
            failedInputStr = input.toString();
            break;
          }
        }

        final outputPathIsPDF = DocumentUtils.hasPDFExtension(outputPath);
        if (!outputPathIsPDF) {
          throw PdfCombinerException(
            PdfCombinerMessages.errorMessageInvalidOutputPath(outputPath),
          );
        } else if (!success) {
          throw PdfCombinerException(
            PdfCombinerMessages.errorMessagePDF(failedInputStr),
          );
        } else {
          final inputPaths = await Future.wait(
            inputs.map((input) async {
              final result = await DocumentUtils.prepareInput(input);
              switch (input) {
                case BytesMergeInput() || UrlMergeInput():
                  temporalFilePaths.add(result);
                case PathMergeInput():
                  break;
              }
              return result;
            }),
          );

          final String? response = await PdfCombinerPlatform.instance
              .mergeMultiplePDFs(
                inputs: inputPaths
                    .map((path) => MergeInput.path(path))
                    .toList(),
                outputPath: outputPath,
              );

          if (response != null &&
              (response == outputPath || response.startsWith("blob:"))) {
            return response;
          }

          final exception = PdfCombinerException(
            response ?? PdfCombinerMessages.errorMessage,
          );
          throw exception;
        }
      } catch (e, stackTrace) {
        Error.throwWithStackTrace(_asPdfCombinerException(e), stackTrace);
      } finally {
        DocumentUtils.removeTemporalFiles(temporalFilePaths);
        DocumentUtils.clearCache();
      }
    }
  }

  /// Creates a PDF from multiple image files.
  ///
  /// This method sends a request to the native platform to create a PDF from the
  /// images specified in the `inputPaths` parameter. The resulting PDF is saved in the
  /// `outputPath` directory.
  ///
  /// Parameters:
  /// - `inputs`: A list of [MergeInput] representing the paths of the images to be converted into a PDF.
  /// - `outputPath`: The directory path where the created PDF should be saved.
  /// - `config`: A configuration object that specifies how to process the images.
  ///   - `rescale`: The scaling configuration for the images (default is the original image).
  ///   - `keepAspectRatio`: Indicates whether to maintain the aspect ratio of the images (default is `true`).
  ///
  /// Returns:
  /// - A `Future<String>` representing the result of the operation (either the success message or an error message).
  static Future<String> createPDFFromMultipleImages({
    required List<MergeInput> inputs,
    required String outputPath,
    PdfFromMultipleImageConfig config = const PdfFromMultipleImageConfig(),
  }) async {
    final temportalFilePaths = <String>[];
    final outputPathIsPDF = DocumentUtils.hasPDFExtension(outputPath);
    if (!outputPathIsPDF) {
      throw PdfCombinerException(
        PdfCombinerMessages.errorMessageInvalidOutputPath(outputPath),
      );
    } else if (inputs.isEmpty) {
      throw PdfCombinerException(
        PdfCombinerMessages.emptyParameterMessage("inputPaths"),
      );
    } else {
      try {
        bool success = true;
        String? failedInputStr;
        int i = 0;

        while (i < inputs.length && success) {
          success = await DocumentUtils.isImage(inputs[i]);
          if (!success) {
            failedInputStr = inputs[i].toString();
          }
          i++;
        }

        if (!success) {
          throw PdfCombinerException(
            PdfCombinerMessages.errorMessageImage(failedInputStr ?? ''),
          );
        } else {
          final inputPaths = await Future.wait(
            inputs.map((input) async {
              final result = await DocumentUtils.prepareInput(input);
              switch (input) {
                case BytesMergeInput() || UrlMergeInput():
                  temportalFilePaths.add(result);
                case PathMergeInput():
                  break;
              }
              return result;
            }),
          );
          final String? response = await PdfCombinerPlatform.instance
              .createPDFFromMultipleImages(
                inputs: inputPaths
                    .map((path) => MergeInput.path(path))
                    .toList(),
                outputPath: outputPath,
                config: config,
              );
          if (response != null &&
              (response == outputPath || response.startsWith("blob:"))) {
            return response;
          } else {
            throw PdfCombinerException(
              response ?? PdfCombinerMessages.errorMessage,
            );
          }
        }
      } catch (e, stackTrace) {
        Error.throwWithStackTrace(_asPdfCombinerException(e), stackTrace);
      } finally {
        DocumentUtils.removeTemporalFiles(temportalFilePaths);
        DocumentUtils.clearCache();
      }
    }
  }

  /// For Creating a Image from PDF
  /// paths selected file path (String). Example user/android.downlaod/MYPDF.pdf
  /// outputPath is output path with filename, example /user/android/download/ABC.pdf
  /// Optional params maxWidth : default set to 360, maxHeight : default set to 360, createOneImage : default set to false.
  ///
  /// Create a list of images from a PDF.
  ///
  /// This method takes a single pdf file path (`inputPath`) representing the pdf file to be extracted,
  /// and an `outputPath` with folder where the resulting list of images should be saved.
  ///
  /// If the operation is successful, it returns the result from the platform-specific implementation.
  /// If an error occurs, it returns a message describing the error.
  ///
  /// Parameters:
  /// - `inputPath`: A string representing the pdf document file path to be extracted.
  /// - `outputDirPath`: A string representing the directory where the list of images should be saved.
  /// - `config`: A configuration object that specifies how to process the images.
  ///   - `rescale`: The scaling configuration for the images (default is the original image).
  ///   - `format`: The file format of the images (default is `ImageFormat.png()`).
  ///   - `createOneImage`: Indicates whether to create a single image or separate images for each page (default is `false`).
  ///
  /// Returns:
  /// - A `Future<List<String>>` representing the result of the operation (either the success message or an error message).
  static Future<List<String>> createImagesFromPDF({
    required MergeInput input,
    required String outputDirPath,
    ImageFromPdfConfig config = const ImageFromPdfConfig(),
  }) async {
    // The assert in ImageFromPdfConfig is stripped from release builds, and a
    // non-positive value would crash the native code.
    final maxPages = config.maxPages;
    if (maxPages != null && maxPages <= 0) {
      throw PdfCombinerException('maxPages must be greater than 0.');
    }

    final quality = config.format.quality;
    if (quality < 1 || quality > 100) {
      throw PdfCombinerException('quality must be between 1 and 100.');
    }

    String? temportalFilePath;
    try {
      bool success = await DocumentUtils.isPDF(input);

      if (!success) {
        String inputTypeMessage;

        switch (input) {
          case BytesMergeInput():
            inputTypeMessage = "File in bytes";
          case PathMergeInput(:final path):
            inputTypeMessage = path;
          case UrlMergeInput(:final url):
            inputTypeMessage = url;
        }

        throw PdfCombinerException(
          PdfCombinerMessages.errorMessagePDF(inputTypeMessage),
        );
      } else {
        final inputPath = await DocumentUtils.prepareInput(input);
        switch (input) {
          case BytesMergeInput() || UrlMergeInput():
            temportalFilePath = inputPath;
          case PathMergeInput():
            break;
        }
        final response = await PdfCombinerPlatform.instance.createImagesFromPDF(
          input: MergeInput.path(inputPath),
          outputPath: outputDirPath,
          config: config,
        );

        if (response != null && response.isNotEmpty) {
          if (response.first.startsWith('blob:') ||
              response.first.contains(outputDirPath)) {
            return response;
          } else {
            throw PdfCombinerException(response.first);
          }
        } else {
          throw PdfCombinerException(PdfCombinerMessages.errorMessage);
        }
      }
    } catch (e, stackTrace) {
      Error.throwWithStackTrace(_asPdfCombinerException(e), stackTrace);
    } finally {
      if (temportalFilePath != null) {
        DocumentUtils.removeTemporalFiles([temportalFilePath]);
      }
      DocumentUtils.clearCache();
    }
  }

  static PdfCombinerException _asPdfCombinerException(Object error) =>
      switch (error) {
        PdfCombinerException() => error,
        PlatformException(:final message, :final code) => PdfCombinerException(
          message ?? code,
          cause: error,
        ),
        _ => PdfCombinerException(error.toString(), cause: error),
      };
}
