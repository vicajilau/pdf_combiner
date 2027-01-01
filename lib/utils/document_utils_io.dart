import 'dart:io';
import 'dart:typed_data';

import 'package:file_magic_number/file_magic_number.dart';
import 'package:path/path.dart' as p;
import 'package:pdf_combiner/pdf_combiner.dart';

/// Utility class for handling document-related checks in a file system environment.
///
/// This implementation is designed for platforms with direct file system access,
/// such as Windows, macOS, Linux, Android, and iOS. The `filePath` parameter
/// should be a valid local file path.
///
/// **Note:** This class is not used on web platforms, which have their own
/// file handling implementation through `DocumentUtilsWeb`.
class DocumentUtils {
  static String _temporalDir = Directory.systemTemp.path;
  static int _temporalFileCount = 0;

  /// Bytes read from a file to detect its type.
  static const _headerLength = 512;

  /// Removes a list of temporary files from the file system.
  ///
  /// This method iterates through the provided list of file paths and deletes
  /// each file if it exists. For security reasons, it only deletes files that
  /// are located within the designated temporary folder returned by
  /// [getTemporalFolderPath].
  ///
  /// The method is automatically skipped when:
  /// - Running in mock mode ([PdfCombiner.isMock] is `true`)
  /// - Running on web platforms
  ///
  /// **Parameters:**
  /// - [paths]: List of absolute file paths to be removed
  static void removeTemporalFiles(List<String> paths) {
    if (!PdfCombiner.isMock) {
      for (final path in paths) {
        // Ensure we only delete files within the designated temporary folder
        if (path.startsWith(getTemporalFolderPath())) {
          final file = File(path);
          if (file.existsSync()) {
            file.deleteSync();
          }
        }
      }
    }
  }

  /// Returns the absolute path to the system's temporary directory.
  ///
  /// By default, this returns the system's temporary directory path
  /// ([Directory.systemTemp.path]). The path can be customized using
  /// [setTemporalFolderPath].
  static String getTemporalFolderPath() => _temporalDir;

  /// Sets a custom temporary folder path for the library to use.
  ///
  /// This method is primarily intended for testing and mocking purposes, allowing
  /// you to control where temporary files are stored during tests. It can also be
  /// used to customize the temporary directory path for the library's operations
  /// on platforms with file system access (Windows, macOS, Linux, Android, iOS).
  ///
  /// **Note:** This setting does not affect web platforms, as they use a different
  /// file handling mechanism.
  ///
  /// **Parameters:**
  /// - [path]: The absolute path to the custom temporary directory
  ///
  /// Example:
  /// ```dart
  /// // In tests
  /// DocumentUtils.setTemporalFolderPath('./example/assets/temp');
  /// ```
  static void setTemporalFolderPath(String path) => _temporalDir = path;

  static final Map<String, Future<Uint8List>> _downloadedUrlBytesCache = {};

  static Future<Uint8List> _downloadUrl(String url) async {
    final client = HttpClient();
    try {
      final request = await client
          .getUrl(Uri.parse(url))
          .timeout(const Duration(seconds: 15));
      final response = await request.close().timeout(
        const Duration(seconds: 15),
      );
      if (response.statusCode != 200) {
        throw Exception(
          'Failed to download: $url (status: ${response.statusCode})',
        );
      }
      final bytes = await response.fold<List<int>>(
        [],
        (prev, element) => prev..addAll(element),
      );
      return Uint8List.fromList(bytes);
    } finally {
      client.close();
    }
  }

  /// Retrieves downloaded bytes from cache or downloads them if not present.
  static Future<Uint8List> getUrlBytes(String url) {
    return _downloadedUrlBytesCache.putIfAbsent(url, () async {
      try {
        return await _downloadUrl(url);
      } catch (e) {
        _downloadedUrlBytesCache.remove(url);
        rethrow;
      }
    });
  }

  /// Clears the cached downloaded bytes.
  static void clearCache() {
    _downloadedUrlBytesCache.clear();
  }

  /// Returns a name for a temporary file that has not been given before, even to
  /// calls made at the same time.
  static String temporalFileName(String prefix, String extension) =>
      '${prefix}_${DateTime.now().microsecondsSinceEpoch}_'
      '${_temporalFileCount++}$extension';

  /// Reads the first bytes of a file, which are enough to detect its type.
  static Future<Uint8List> _readHeader(String path) async {
    final builder = BytesBuilder();
    await File(path).openRead(0, _headerLength).forEach(builder.add);
    return builder.takeBytes();
  }

  /// Determines whether the given file path corresponds to a PDF file.
  ///
  /// This method uses the file's magic number (file signature) to accurately
  /// detect if the file is a PDF, regardless of its extension. This is more
  /// reliable than checking only the file extension.
  ///
  /// **Parameters:**
  /// - [input]: The [MergeInput] to check
  ///
  /// **Returns:** `true` if the file is a valid PDF, `false` otherwise
  /// (including when an error occurs during detection)
  static Future<bool> isPDF(MergeInput input) async {
    final FileMagicNumberType fileType;
    switch (input) {
      case PathMergeInput(:final path):
        final bytes = await _readHeader(path);
        fileType = FileMagicNumber.detectFileTypeFromBytes(bytes);
      case BytesMergeInput(:final bytes):
        fileType = FileMagicNumber.detectFileTypeFromBytes(bytes);
      case UrlMergeInput(:final url):
        final bytes = await getUrlBytes(url);
        fileType = FileMagicNumber.detectFileTypeFromBytes(bytes);
    }
    return fileType == FileMagicNumberType.pdf;
  }

  /// Checks if the given file path has a PDF extension.
  ///
  /// This is a simple extension check and does not verify if the file is
  /// actually a valid PDF. For accurate PDF detection, use [isPDF] instead.
  ///
  /// **Parameters:**
  /// - [filePath]: The file path to check
  ///
  /// **Returns:** `true` if the file has a `.pdf` extension, `false` otherwise
  /// static bool hasPDFExtension(String filePath) =>
  ///     p.extension(filePath) == ".pdf";
  static bool hasPDFExtension(String filePath) =>
      p.extension(filePath).toLowerCase() == ".pdf";

  /// Determines whether the given file path corresponds to an image file.
  ///
  /// This method uses the file's magic number (file signature) to detect if
  /// the file is a PNG, JPEG/JPG or HEIC image, regardless of its extension.
  ///
  /// **Currently supported image formats:**
  /// - PNG
  /// - JPEG/JPG
  /// - HEIC
  ///
  /// **Parameters:**
  /// - [input]: The [MergeInput] to check
  ///
  /// **Returns:** `true` if the file is a PNG or JPEG image, `false` otherwise
  /// (including when an error occurs during detection)
  static Future<bool> isImage(MergeInput input) async {
    final FileMagicNumberType fileType;
    switch (input) {
      case PathMergeInput(:final path):
        final bytes = await _readHeader(path);
        fileType = FileMagicNumber.detectFileTypeFromBytes(bytes);
      case BytesMergeInput(:final bytes):
        fileType = FileMagicNumber.detectFileTypeFromBytes(bytes);
      case UrlMergeInput(:final url):
        final bytes = await getUrlBytes(url);
        fileType = FileMagicNumber.detectFileTypeFromBytes(bytes);
    }
    return fileType == FileMagicNumberType.png ||
        fileType == FileMagicNumberType.jpg ||
        fileType == FileMagicNumberType.heic;
  }

  /// Prepares a [MergeInput] for processing.
  ///
  /// If the input is a path, it returns the path as is.
  /// If the input is bytes or url, it creates a temporary file from the bytes and returns the path to the temporary file.
  ///
  /// **Parameters:**
  /// - [input]: The [MergeInput] to prepare
  ///
  /// **Returns:** The path to the prepared input file
  static Future<String> prepareInput(MergeInput input) async {
    switch (input) {
      case PathMergeInput(:final path):
        return path;
      case BytesMergeInput(:final bytes):
        return await _writeBytesToTempFile(bytes);
      case UrlMergeInput(:final url):
        final bytes = await getUrlBytes(url);
        return await _writeBytesToTempFile(bytes);
    }
  }

  static Future<String> _writeBytesToTempFile(Uint8List bytes) async {
    final tempDirPath = getTemporalFolderPath();
    final tempDir = Directory(tempDirPath);
    if (!await tempDir.exists()) {
      await tempDir.create(recursive: true);
    }
    final fileType = FileMagicNumber.detectFileTypeFromBytes(bytes);
    String ext;
    String prefix;
    switch (fileType) {
      case FileMagicNumberType.pdf:
        ext = '.pdf';
        prefix = 'pdf_input';
        break;
      case FileMagicNumberType.png:
        ext = '.png';
        prefix = 'image_input';
        break;
      case FileMagicNumberType.jpg:
        ext = '.jpg';
        prefix = 'image_input';
        break;
      case FileMagicNumberType.heic:
        ext = '.heic';
        prefix = 'image_input';
        break;
      default:
        ext = '.dat';
        prefix = 'input';
    }

    final tempPath = p.join(tempDirPath, temporalFileName(prefix, ext));
    final file = File(tempPath);
    await file.writeAsBytes(bytes);
    return tempPath;
  }
}
