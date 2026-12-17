import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:helmy/data/repositories/conversation_repository_engines.dart';
import 'package:helmy/data/repositories/session_repository_local.dart';
import 'package:helmy/data/repositories/settings_repository.dart';
import 'package:helmy/data/services/engines/engine_registry.dart';
import 'package:helmy/data/services/engines/engine_router.dart';
import 'package:helmy/data/services/engines/usage_meter.dart';
import 'package:helmy/domain/models/chat_item.dart';
import 'package:helmy/domain/models/session.dart';
import 'package:helmy/ui/chat/view_models/chat_view_model.dart';
import 'package:helmy/ui/chat/widgets/chat_items.dart';
import 'package:helmy/ui/core/ashlar/app.dart';
import 'package:helmy/utils/result.dart';
import 'package:provider/provider.dart';

import 'support/storage.dart';

/// Commands waiting for the person (the owner, 2026-12-16: four cards stacked, each
/// headed "This chat allows edits; commands ask you first.", the command itself under
/// a fold): one card for those in a row, each command in full, answered one by one or
/// all at once.
void main() {
  testWidgets('waiting commands in a row are one card, each shown in full', (tester) async {
    final root = Directory.systemTemp.createTempSync('asks');
    addTearDown(() => root.deleteSync(recursive: true));
    final storage = storageAt(root);
    final sessions = SessionRepositoryLocal(storage);
    final meter = UsageMeter();
    final repo = ConversationRepositoryEngines(
      engines: EngineRegistry([]),
      router: HeadroomRouter(meter),
      meter: meter,
      storage: storage,
      sessions: sessions,
    );
    late ChatViewModel vm;
    PermissionPrompt waiting(String id) => PermissionPrompt(
      requestId: 'r$id',
      toolName: 'Bash',
      input: {'command': id},
      suggestions: const [],
      toolUseId: id,
    )..decision = .waiting;
    await tester.runAsync(() async {
      final created = (await sessions.create(cwd: root.path) as Ok).value as Session;
      repo.of(created.id)
        ..loaded = true
        ..items.addAll([
          UserMessage('review the board'),
          for (final cmd in ['git fetch origin', 'gh pr list', 'npm test'])
            ToolCall(id: cmd, name: 'Bash', input: {'command': cmd}),
          for (final cmd in ['git fetch origin', 'gh pr list', 'npm test']) waiting(cmd),
        ]);
      // What one wants to do, in plain words, leads its row (the owner, 2026-12-17).
      repo.of(created.id).items.whereType<PermissionPrompt>().last.why = 'Run the tests';
      repo.of(created.id).items.addAll([]);
      vm = ChatViewModel(sessionId: created.id, sessions: sessions, conversations: repo);
    });
    final rows = buildRows(vm);
    // The message, and one card for the three.
    expect(rows, hasLength(2));
    final settings = SettingsRepositoryLocal(storage);
    await tester.pumpWidget(
      ChangeNotifierProvider<SettingsRepository>.value(
        value: settings,
        child: AshlarApp(
          home: SingleChildScrollView(child: Column(children: [for (final r in rows) r.child])),
        ),
      ),
    );
    expect(find.text('3 commands wait for you'), findsOneWidget);
    for (final cmd in ['git fetch origin', 'gh pr list', 'npm test']) {
      expect(find.text(cmd), findsOneWidget);
    }
    expect(find.text('Run the tests'), findsOneWidget);
    expect(find.text('Go ahead with all'), findsOneWidget);
    expect(find.textContaining('This chat allows edits'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    repo.dispose();
  });
}
