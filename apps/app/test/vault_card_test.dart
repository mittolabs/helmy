import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:helmy/data/repositories/conversation_repository_engines.dart';
import 'package:helmy/data/repositories/session_repository_local.dart';
import 'package:helmy/data/repositories/settings_repository.dart';
import 'package:helmy/data/services/desktop_service.dart';
import 'package:helmy/data/services/engines/engine_registry.dart';
import 'package:helmy/data/services/engines/engine_router.dart';
import 'package:helmy/data/services/engines/usage_meter.dart';
import 'package:helmy/data/services/storage_service.dart';
import 'package:helmy/data/services/vault_tools.dart';
import 'package:helmy/domain/models/chat_item.dart';
import 'package:helmy/domain/models/session.dart';
import 'package:helmy/ui/chat/view_models/chat_view_model.dart';
import 'package:helmy/ui/chat/widgets/chat_screen.dart';
import 'package:helmy/ui/core/ashlar/app.dart';
import 'package:helmy/ui/core/ashlar/app_theme.dart';
import 'package:helmy/utils/result.dart';
import 'package:provider/provider.dart';

/// A go-ahead for a long script, in a small window (the owner, 2026-12-17: a
/// 60-line cleanup script pushed the card's buttons off the window, and the card
/// sits outside the chat's scrolling).
void main() {
  testWidgets("a long command scrolls in its own box and the card's buttons stay in reach", (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late ChatViewModel vm;
    late SettingsRepository settings;
    late Session session;
    await tester.runAsync(() async {
      final root = await Directory.systemTemp.createTemp('vaultcard');
      final storage = StorageService(root: () async => root);
      final sessions = SessionRepositoryLocal(storage);
      settings = SettingsRepositoryLocal(storage);
      final meter = UsageMeter();
      final repo = ConversationRepositoryEngines(
        engines: EngineRegistry([]),
        router: HeadroomRouter(meter),
        meter: meter,
        storage: storage,
        sessions: sessions,
      );
      session = (await sessions.create(cwd: root.path) as Ok).value as Session;
      repo.of(session.id)
        ..loaded = true
        ..items.add(UserMessage('clean up my disk'));
      vm = ChatViewModel(
        sessionId: session.id,
        sessions: sessions,
        conversations: repo,
        settings: settings,
      );
    });
    final requests = VaultRequests();
    final script = [for (var i = 0; i < 200; i++) 'echo line $i'].join('\n');
    final r = VaultRequest(
      session: session.id,
      name: 'MYSQL_ROOT_PASSWORD',
      why: script,
      question: 'Delete the unused test databases, freeing about 20 GB?',
    );
    var answered = false;
    unawaited(requests.ask(r).then((yes) => answered = yes));
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<SettingsRepository>.value(value: settings),
          ChangeNotifierProvider<VaultRequests>.value(value: requests),
          Provider(create: (_) => DesktopService()),
        ],
        child: AshlarApp(
          theme: appTheme,
          darkTheme: appDarkTheme,
          home: ChatScreen(viewModel: vm),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Delete the unused test databases, freeing about 20 GB?'), findsOneWidget);
    final go = find.text('Go ahead');
    expect(go, findsOneWidget);
    // In the window, not pushed below it.
    final at = tester.getCenter(go);
    expect(at.dy, lessThan(640), reason: 'the button is on screen');
    expect(at.dy, greaterThan(0));
    // The command's box is at most a third of the window, and scrolls to its end.
    final scroll = find.ancestor(of: find.text(script), matching: find.byType(Scrollable)).first;
    final box = tester.getSize(
      find.ancestor(of: find.text(script), matching: find.byType(Scrollable)).first,
    );
    expect(box.height, lessThanOrEqualTo(640 * .3 + 1));
    await tester.drag(scroll, const Offset(0, -4000));
    await tester.pump();
    await tester.tap(go);
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    expect(answered, isTrue, reason: 'Go ahead reached the vault');
    await tester.pumpWidget(const SizedBox());
  });
}
