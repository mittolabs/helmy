import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:helmy/data/repositories/conversation_repository_engines.dart';
import 'package:helmy/data/repositories/session_repository_local.dart';
import 'package:helmy/data/repositories/settings_repository.dart';
import 'package:helmy/data/services/engines/engine_registry.dart';
import 'package:helmy/data/services/engines/engine_router.dart';
import 'package:helmy/data/services/engines/usage_meter.dart';
import 'package:helmy/domain/models/session.dart';
import 'package:helmy/domain/models/settings.dart';
import 'package:helmy/ui/core/ashlar/app.dart';
import 'package:helmy/ui/core/ashlar/app_theme.dart';
import 'package:helmy/ui/shell/view_models/sidebar_view_model.dart';
import 'package:helmy/ui/shell/widgets/shell_screen.dart';
import 'package:helmy/utils/format.dart';
import 'package:helmy/utils/result.dart';
import 'package:provider/provider.dart';

import 'support/storage.dart';

/// A chat list row shows what the person chose under its title.
void main() {
  testWidgets("a row's time goes when the setting is off, and comes back", (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late SidebarViewModel vm;
    late SettingsRepository settings;
    late Session s;
    late Directory root;
    await tester.runAsync(() async {
      root = await Directory.systemTemp.createTemp('rows');
      final storage = storageAt(root);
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
      s = (await sessions.create(cwd: root.path, title: 'Fix the login') as Ok).value as Session;
      vm = SidebarViewModel(sessions: sessions, conversations: repo, settings: settings);
    });
    await tester.pumpWidget(
      ChangeNotifierProvider<SettingsRepository>.value(
        value: settings,
        child: AshlarApp(
          theme: appTheme,
          darkTheme: appDarkTheme,
          home: ShellScreen(viewModel: vm, selectedId: null, child: const SizedBox()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Fix the login'), findsOneWidget);
    final time = ago(s.updatedAt);
    expect(find.text(time), findsOneWidget);

    await tester.runAsync(() => settings.save(settings.settings.copyWith(rowTime: false)));
    await tester.pumpAndSettle();
    expect(find.text(time), findsNothing);
    expect(find.text('Fix the login'), findsOneWidget);

    await tester.runAsync(() => settings.save(settings.settings.copyWith(rowTime: true)));
    await tester.pumpAndSettle();
    expect(find.text(time), findsOneWidget);
    expect(const AppSettings().rowLine && const AppSettings().rowChanges, isTrue);
    await tester.runAsync(() => deleteFolder(root));
  });
}
