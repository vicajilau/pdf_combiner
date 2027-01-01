@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_combiner/web/script_loader.dart';
import 'package:web/web.dart';

void main() {
  int tagsOf(String src) =>
      document.querySelectorAll('script[src="$src"]').length;

  test('a loaded script is added only once', () async {
    const src = 'data:text/javascript,void 0';

    final first = loadScript(src);
    expect(loadScript(src), same(first));
    await first;
    await loadScript(src);

    expect(tagsOf(src), 1);
  });

  test('a failed script is tried again', () async {
    const src = 'missing-script.js';

    final first = loadScript(src);
    await expectLater(first, throwsException);
    expect(tagsOf(src), 0);

    final second = loadScript(src);
    expect(second, isNot(same(first)));
    await expectLater(second, throwsException);
  });
}
