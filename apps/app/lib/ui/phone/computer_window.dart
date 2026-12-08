import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../data/repositories/settings_repository.dart';
import '../../data/services/desktop_service.dart';
import '../../data/services/remote/port_forward.dart';
import '../../data/services/remote/remote_crypto.dart';
import '../../data/services/remote/remote_link.dart';
import '../core/ashlar/button.dart';
import '../core/ashlar/input.dart';
import '../core/ashlar/theme.dart';
import 'phone_shell.dart';

/// Another of the person's computers, opened in this window: its chats, as
/// a paired phone has them, to read, start and steer there. What runs, runs
/// on that computer; a dev server there opens here through a forwarded port.
class ComputerWindow extends StatefulWidget {
  const ComputerWindow({super.key, required this.index});

  /// Which of the paired computers (Settings, Phone), in their order.
  final int index;

  @override
  State<ComputerWindow> createState() => _ComputerWindowState();
}

class _ComputerWindowState extends State<ComputerWindow> {
  RemoteLink? _link;
  PhoneLook _look = PhoneLook.system;
  final _port = TextEditingController();

  /// Ports of that computer open here, by its port.
  final _forwards = <int, PortForward>{};
  String? _trouble;

  @override
  void initState() {
    super.initState();
    final computers = context.read<SettingsRepository>().settings.computers;
    final pairing = widget.index < computers.length ? Pairing.parse(computers[widget.index]) : null;
    if (pairing != null) {
      _link = RemoteLink(pairing);
      unawaited(_link!.connect());
    }
  }

  @override
  void dispose() {
    for (final f in _forwards.values) {
      unawaited(f.stop());
    }
    _port.dispose();
    _link?.dispose();
    super.dispose();
  }

  /// Opens that computer's localhost:[port] in the browser here.
  Future<void> _open() async {
    final port = int.tryParse(_port.text.trim());
    if (port == null || port < 1 || port > 65535) {
      setState(() => _trouble = 'A port is a number, like 3000.');
      return;
    }
    final f = _forwards[port] ??= await PortForward.start(_link!, port);
    if (!mounted) return;
    setState(() => _trouble = null);
    DesktopService? desktop;
    try {
      desktop = context.read<DesktopService>();
    } on ProviderNotFoundException {
      desktop = null;
    }
    await desktop?.open('${f.url}');
  }

  @override
  Widget build(BuildContext context) {
    final link = _link;
    if (link == null) {
      return const Center(child: Text('That computer is no longer paired.'));
    }
    final t = AshlarTheme.of(context);
    final muted = t.text.sm.copyWith(color: t.colors.mutedForeground);
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Container(
          padding: const .symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: t.colors.background,
            border: Border(bottom: BorderSide(color: t.colors.border)),
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: .center,
            children: [
              Text('${link.pairing.name}: open its localhost', style: muted),
              SizedBox(
                width: 90,
                child: Input(
                  controller: _port,
                  placeholder: '3000',
                  semanticLabel: 'Port on ${link.pairing.name}',
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onSubmitted: (_) => unawaited(_open()),
                ),
              ),
              Button(
                variant: .outline,
                size: .sm,
                onPressed: () => unawaited(_open()),
                child: const Text('Open here'),
              ),
              for (final f in _forwards.values)
                Text(':${f.remotePort} is at ${f.url.authority}', style: muted),
              if (_trouble case final w?)
                Text(w, style: t.text.sm.copyWith(color: t.colors.destructive)),
            ],
          ),
        ),
        Expanded(
          child: PhoneShell(
            link: link,
            look: _look,
            onLook: (l) => setState(() => _look = l),
            onUnpair: () => context.go('/'),
            leaveLabel: 'Back to this computer',
          ),
        ),
      ],
    );
  }
}
