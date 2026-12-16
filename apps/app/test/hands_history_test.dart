import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:helmy/data/repositories/hands_repository.dart';
import 'package:helmy/data/repositories/memory_repository.dart';
import 'package:helmy/data/repositories/settings_repository.dart';
import 'package:helmy/data/services/desktop_service.dart';
import 'package:helmy/data/services/engines/engine_registry.dart';
import 'package:helmy/data/services/engines/usage_meter.dart';
import 'package:helmy/data/services/hands/hands_log.dart';
import 'package:helmy/domain/hands.dart';
import 'package:helmy/domain/models/settings.dart';
import 'package:helmy/ui/core/ashlar/app.dart';
import 'package:helmy/ui/core/ashlar/app_theme.dart';
import 'package:helmy/ui/settings/view_models/settings_view_model.dart';
import 'package:helmy/ui/settings/widgets/settings_screen.dart';
import 'package:helmy/utils/platform.dart';
import 'package:provider/provider.dart';

import '../testing/fake_repositories.dart';
import 'hands_fakes.dart';

/// Past Hands chats in Settings: read whole, copied, deleted. With HANDS_LOG
/// (a log folder) and HANDS_PNG it pictures the page on those chats.
void main() {
  testWidgets('a past chat is read, copied and deleted in Settings', (tester) async {
    final was = Desktop.current;
    Desktop.current = Desktop.mac;
    addTearDown(() => Desktop.current = was);
    tester.view.physicalSize = const Size(2400, 1800);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final shown = Platform.environment['HANDS_LOG'], png = Platform.environment['HANDS_PNG'];
    final dir = Directory.systemTemp.createTempSync('hands-history');
    addTearDown(() => dir.deleteSync(recursive: true));
    final log = HandsLog(Directory(shown ?? dir.path));
    if (shown == null) {
      log
        ..begin(const {})
        ..add('you', {'text': 'send it to Ana'})
        ..add('sent', {'text': 'send it to Ana\n\nIn front: Mail'})
        ..add('said', {'text': 'Sent.'})
        ..end();
    }
    final settings = FakeSettingsRepository(const AppSettings());
    final engines = EngineRegistry([]);
    final hands = HandsRepository(
      engines: engines,
      meter: UsageMeter(),
      settings: () => settings.settings,
      driver: FakeDriver(const WindowView(pid: 1, app: 'A', appId: 'a')),
      screen: FakeScreen(),
      cwd: () => '/tmp',
      log: log,
    );
    addTearDown(hands.dispose);
    final vm = SettingsViewModel(
      settings: settings,
      engines: engines,
      meter: UsageMeter(),
      memory: MemoryRepositoryEngines(engines),
    )..section = SettingsSection.hands;
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
      call,
    ) async {
      if (call.method == 'Clipboard.setData') copied = '${(call.arguments as Map)['text']}';
      return null;
    });
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<SettingsRepository>.value(value: settings),
          ChangeNotifierProvider<HandsRepository>.value(value: hands),
          Provider(create: (_) => engines),
          Provider(create: (_) => DesktopService()),
        ],
        child: AshlarApp(
          theme: appTheme,
          darkTheme: appDarkTheme,
          home: SettingsScreen(viewModel: vm),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    Future<void> picture(String name) async {
      if (png == null) return;
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
      await tester.pump(const Duration(milliseconds: 300));
      await expectLater(find.byType(AshlarApp), matchesGoldenFile('$png/$name.png'));
    }

    await tester.ensureVisible(find.text('Read').first);
    await tester.pump(const Duration(milliseconds: 300));
    await picture('list');
    await tester.tap(find.text('Read').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await picture('chat');
    expect(find.text('Sent to the model', findRichText: true), findsWidgets);
    await tester.tap(find.bySemanticsLabel('Show everything'));
    await tester.pump(const Duration(milliseconds: 300));
    await picture('talk');
    expect(find.text('Sent to the model', findRichText: true), findsNothing);
    await tester.tap(find.text('Copy transcript'));
    await tester.pump(const Duration(milliseconds: 300));
    if (shown != null) return;
    expect(copied, allOf(contains('send it to Ana'), contains('Sent.')));
    await tester.tap(find.text('Close').last);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.bySemanticsLabel('Delete send it to Ana'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('No Hands chats kept yet.'), findsOneWidget);
    expect(log.chats(), isEmpty);
  });
}
