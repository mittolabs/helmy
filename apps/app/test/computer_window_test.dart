import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:helmy/data/repositories/chat_repository.dart';
import 'package:helmy/data/repositories/conversation_repository_engines.dart';
import 'package:helmy/data/repositories/session_repository_local.dart';
import 'package:helmy/data/repositories/settings_repository.dart';
import 'package:helmy/data/services/engines/engine_registry.dart';
import 'package:helmy/data/services/engines/engine_router.dart';
import 'package:helmy/data/services/engines/usage_meter.dart';
import 'package:helmy/data/services/remote/remote_crypto.dart';
import 'package:helmy/data/services/remote/remote_server.dart';
import 'package:helmy/domain/models/session.dart';
import 'package:helmy/ui/core/ashlar/app.dart';
import 'package:helmy/ui/phone/computer_window.dart';
import 'package:helmy/utils/result.dart';
import 'package:provider/provider.dart';

import 'support/storage.dart';

/// Another computer, opened in this window: its chats, over its pairing.
void main() {
  testWidgets("a paired computer's chats show here, and its ports open here", (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final key = Pairing.newKey();
    const port = 47931;
    late Directory root;
    late RemoteServer server;
    late SettingsRepository settings;
    late ConversationRepositoryEngines repo;
    late ChatRepository chats;
    await tester.runAsync(() async {
      root = await Directory.systemTemp.createTemp('computer');
      // That computer: one chat.
      final there = storageAt(Directory('${root.path}/there')..createSync());
      final sessions = SessionRepositoryLocal(there);
      chats = ChatRepository(there, sessions);
      await chats.load();
      final meter = UsageMeter();
      repo = ConversationRepositoryEngines(
        engines: EngineRegistry([]),
        router: HeadroomRouter(meter),
        meter: meter,
        storage: there,
        sessions: sessions,
      );
      (await sessions.create(cwd: root.path, title: 'Windows build') as Ok).value as Session;
      server = RemoteServer(
        sessions: sessions,
        conversations: repo,
        chats: chats,
        port: port,
        pages: Directory('${root.path}/pages'),
      );
      await server.start(key);
      // This computer: paired with it.
      settings = SettingsRepositoryLocal(storageAt(Directory('${root.path}/here')..createSync()));
      final p = Pairing(hosts: const ['127.0.0.1'], port: port, key: key, name: 'PC');
      await settings.save(settings.settings.copyWith(computers: [p.link]));
    });

    await tester.pumpWidget(
      ChangeNotifierProvider<SettingsRepository>.value(
        value: settings,
        child: const AshlarApp(home: ComputerWindow(index: 0)),
      ),
    );
    // Connected: its list behind the menu, as on a phone.
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pump();
    // A port there, opened here: a forward starts, and says where it is.
    // (What crosses it is remote_test's; flutter_test fakes HTTP here.)
    await tester.enterText(find.bySemanticsLabel('Port on PC'), '5173');
    await tester.tap(find.text('Open here'));
    for (
      var i = 0;
      i < 40 && find.textContaining(':5173 is at localhost:').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    expect(find.textContaining(':5173 is at localhost:'), findsOneWidget);
    await tester.enterText(find.bySemanticsLabel('Port on PC'), '99999');
    await tester.tap(find.text('Open here'));
    await tester.pump();
    expect(find.text('A port is a number, like 3000.'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Chats'));
    for (var i = 0; i < 60 && find.text('Windows build').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    expect(find.text('Windows build'), findsWidgets);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await server.stop();
      repo.dispose();
      chats.dispose();
      await deleteFolder(root);
    });
  });
}
