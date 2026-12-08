import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:helmy/data/services/engines/claude/claude_engine.dart';
import 'package:helmy/domain/models/settings.dart';

/// Sandbox commands: Claude Code's own sandbox, where it has one.
void main() {
  test("on, Claude Code starts with its sandbox, and sandboxed commands don't ask", () {
    expect(ClaudeEngine.claudeSettings(), isNull);
    expect(ClaudeEngine.claudeSettings(fast: true), {'fastMode': true});
    final on = ClaudeEngine.claudeSettings(sandbox: true);
    if (Platform.isWindows) {
      expect(on, isNull, reason: 'no sandbox on Windows');
    } else {
      expect(on, {
        'sandbox': {'enabled': true, 'autoAllowBashIfSandboxed': true},
      });
    }
  });

  test('off by default, and kept', () {
    expect(const AppSettings().sandboxCommands, isFalse);
    final kept = AppSettings.fromJson(const AppSettings(sandboxCommands: true).toJson());
    expect(kept.sandboxCommands, isTrue);
  });
}
