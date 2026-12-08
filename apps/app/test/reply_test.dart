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

/// Reply quotes an answer in the next message; nothing is sent by itself.
void main() {
  testWidgets('Reply puts the answer in the next message as a quote', (tester) async {
    final root = Directory.systemTemp.createTempSync('reply');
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
    await tester.runAsync(() async {
      final created = (await sessions.create(cwd: root.path) as Ok).value as Session;
      repo.of(created.id)
        ..loaded = true
        ..items.addAll([
          UserMessage('Which port?'),
          AssistantText('1', 'It listens on 8080.'),
          TurnSummary(ok: true),
        ]);
      vm = ChatViewModel(sessionId: created.id, sessions: sessions, conversations: repo);
    });
    await tester.pumpWidget(
      ChangeNotifierProvider<SettingsRepository>.value(
        value: SettingsRepositoryLocal(storage),
        child: AshlarApp(
          home: ListenableBuilder(
            listenable: vm,
            builder: (context, _) => Column(children: [for (final r in buildRows(vm)) r.child]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Reply'));
    await tester.pump();
    expect(vm.comments.single.quote, 'It listens on 8080.');
    expect(vm.items.whereType<UserMessage>(), hasLength(1), reason: 'nothing sent');

    vm.dispose();
    repo.dispose();
    await tester.runAsync(() => deleteFolder(root));
  });
}
