@Tags(['live'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:helmy/data/services/hands/for_me.dart';

/// The model on this computer, through Ollama, judging real lines. Needs a
/// model of 2 GB or more.
void main() {
  test('real requests go to Hands; a song and a remark to someone do not', () async {
    final f = ForMe();
    const last = 'The first 50 GitHub messages are in Trash.';
    for (final (said, want) in [
      ('Okay. Go teach me how HPS works with their orders.', true),
      ('Explain what this error means.', true),
      ('What are you doing?', true),
      ('Close most of these tabs.', true),
      ("Yeah, I'll be there in five minutes, just finishing this.", false),
      ('Play, winging, little jet, like, Hell no, rolling, rolling', false),
    ]) {
      expect(
        await f.check(said, last: last, wait: const Duration(seconds: 20)),
        want,
        reason: said,
      );
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
