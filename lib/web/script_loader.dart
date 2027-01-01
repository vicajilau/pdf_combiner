import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart';

final Map<String, Future<void>> _scripts = {};

/// Adds the script at [src] to the document, once.
///
/// Calls for a script that is loading or loaded share the same future. A failed
/// load is forgotten, so that the next call tries again. Scripts that did load
/// are never added twice, as running them again can fail.
Future<void> loadScript(String src) => _scripts[src] ??= _addScript(src);

Future<void> _addScript(String src) {
  final completer = Completer<void>();
  final script = document.createElement('script') as HTMLScriptElement;
  script.src = src;
  script.type = 'text/javascript';

  script.onload = ((Event _) => completer.complete()).toJS;
  script.onerror = ((Event _) {
    script.remove();
    _scripts.remove(src);
    completer.completeError(
      Exception('Failed to load dependency script: $src'),
    );
  }).toJS;

  document.head?.appendChild(script);
  return completer.future;
}
