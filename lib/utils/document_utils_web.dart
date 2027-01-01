import 'dart:js_interop';
import 'dart:typed_data';

import 'package:file_magic_number/file_magic_number.dart';
import 'package:path/path.dart' as p;
import 'package:pdf_combiner/models/merge_input.dart';
import 'package:web/web.dart' as web;

/// Utility class for handling document-related checks in a web environment.
///
/// This implementation is designed for web platforms where `dart:io` is not available.
/// It uses `package:file_magic_number` for file type detection, which is compatible
/// with both native and web platforms.
class DocumentUtils {
  static String _temporalDir = '';
  static int _temporalFileCount = 0;

  /// Removes a list of temporary files (blob URLs) on web.
  static void removeTemporalFiles(List<String> paths) {
    for (final path in paths) {
      if (path.startsWith('blob:')) {
        web.URL.revokeObjectURL(path);
      }
    }
  }

  /// Returns the temporary directory path.
  ///
  /// On web, this returns the value set by [setTemporalFolderPath] or an empty
  /// string by default.
  static String getTemporalFolderPath() => _temporalDir;

  /// Sets a custom temporary folder path.
  ///
  /// This is primarily for maintaining interface parity with the native
  /// implementation.
  static void setTemporalFolderPath(String path) => _temporalDir = path;
  static final Map<String, Future<Uint8List>> _downloadedUrlBytesCache = {};

  static Future<Uint8List> _downloadUrl(String url) async {
    final response = await web.window.fetch(url.toJS).toDart;
    if (!response.ok) {
      throw Exception('Failed to download: $url (status: ${response.status})');
    }
    final arrayBuffer = await response.arrayBuffer().toDart;
    return arrayBuffer.toDart.asUint8List();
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

  /// Returns a name for a temporary file that has not been given before.
  static String temporalFileName(String prefix, String extension) =>
      '${prefix}_${DateTime.now().microsecondsSinceEpoch}_'
      '${_temporalFileCount++}$extension';

  static Future<bool> isPDF(MergeInput input) async {
    final FileMagicNumberType fileType;
    switch (input) {
      case PathMergeInput(:final path):
        final bytes = await FileMagicNumber.getBytesFromPathOrBlob(path);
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
  static bool hasPDFExtension(String filePath) =>
      p.extension(filePath).toLowerCase() == ".pdf";

  static Future<bool> isImage(MergeInput input) async {
    final FileMagicNumberType fileType;
    switch (input) {
      case PathMergeInput(:final path):
        final bytes = await FileMagicNumber.getBytesFromPathOrBlob(path);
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

  /// Creates a Blob URL from the given bytes with the correct MIME type.
  static String createBlobUrl(Uint8List bytes) {
    final fileType = FileMagicNumber.detectFileTypeFromBytes(bytes);
    String type = '';

    switch (fileType) {
      case FileMagicNumberType.pdf:
        type = 'application/pdf';
        break;
      case FileMagicNumberType.png:
        type = 'image/png';
        break;
      case FileMagicNumberType.jpg:
        type = 'image/jpeg';
        break;
      case FileMagicNumberType.heic:
        type = 'image/heic';
        break;
      default:
        type = 'application/octet-stream';
    }

    final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: type));
    return web.URL.createObjectURL(blob);
  }

  /// Process a [MergeInput] and return a valid file path or blob URL.
  ///
  /// - [MergeInput.path]: Returns the path as-is.
  /// - [MergeInput.bytes]: Creates a blob URL and returns it.
  /// - [MergeInput.url]: Downloads URL, creates a blob URL and returns it.
  static Future<String> prepareInput(MergeInput input) async {
    switch (input) {
      case PathMergeInput(:final path):
        return path;
      case BytesMergeInput(:final bytes):
        return createBlobUrl(bytes);
      case UrlMergeInput(:final url):
        final bytes = await getUrlBytes(url);
        return createBlobUrl(bytes);
    }
  }
}
