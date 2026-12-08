import 'dart:io';

import '../../utils/platform.dart';

/// How much room a computer has left, as it measured itself: memory that can
/// be had (free, and what the system gives back on demand) and disk free
/// where the person's files are, in bytes. A figure it could not read is null.
typedef MachineLoad = ({int? memFree, int? memTotal, int? diskFree, int? diskTotal});

/// [l] as sent between computers.
Map<String, Object?> loadToJson(MachineLoad l) => {
  'memFree': l.memFree,
  'memTotal': l.memTotal,
  'diskFree': l.diskFree,
  'diskTotal': l.diskTotal,
};

MachineLoad loadFromJson(Map<String, Object?> j) => (
  memFree: (j['memFree'] as num?)?.toInt(),
  memTotal: (j['memTotal'] as num?)?.toInt(),
  diskFree: (j['diskFree'] as num?)?.toInt(),
  diskTotal: (j['diskTotal'] as num?)?.toInt(),
);

/// This computer's load, read the way each system reports it.
Future<MachineLoad> measureLoad() async {
  final (memFree, memTotal) = await _memory();
  final (diskFree, diskTotal) = await _disk();
  return (memFree: memFree, memTotal: memTotal, diskFree: diskFree, diskTotal: diskTotal);
}

Future<String?> _run(String exe, List<String> args) async {
  try {
    final r = await Process.run(exe, args).timeout(const Duration(seconds: 5));
    return r.exitCode == 0 ? '${r.stdout}' : null;
  } on Object {
    return null;
  }
}

Future<(int?, int?)> _memory() async {
  if (Platform.isMacOS) {
    final (vm, size) = await (
      _run('vm_stat', const []),
      _run('sysctl', const ['-n', 'hw.memsize']),
    ).wait;
    return (vm == null ? null : macAvailable(vm), int.tryParse(size?.trim() ?? ''));
  }
  if (Platform.isLinux) {
    try {
      return linuxMemory(await File('/proc/meminfo').readAsString());
    } on Object {
      return (null, null);
    }
  }
  if (Platform.isWindows) {
    final out = await _run('powershell', const [
      '-NoProfile',
      '-Command',
      r'$o = Get-CimInstance Win32_OperatingSystem; "$($o.FreePhysicalMemory) $($o.TotalVisibleMemorySize)"',
    ]);
    final kb = out?.trim().split(RegExp(r'\s+')).map(int.tryParse).toList();
    if (kb == null || kb.length != 2) return (null, null);
    return (kb[0] == null ? null : kb[0]! * 1024, kb[1] == null ? null : kb[1]! * 1024);
  }
  return (null, null);
}

Future<(int?, int?)> _disk() async {
  if (Platform.isWindows) {
    final drive = (Platform.environment['SystemDrive'] ?? 'C:').replaceAll(':', '');
    final out = await _run('powershell', [
      '-NoProfile',
      '-Command',
      '\$d = Get-PSDrive $drive; "\$(\$d.Free) \$(\$d.Used)"',
    ]);
    final b = out?.trim().split(RegExp(r'\s+')).map(int.tryParse).toList();
    if (b == null || b.length != 2 || b.contains(null)) return (null, null);
    return (b[0], b[0]! + b[1]!);
  }
  final out = await _run('df', ['-k', homeDir]);
  return out == null ? (null, null) : dfFree(out);
}

/// Memory to be had on a Mac, from `vm_stat`: free, inactive, speculative and
/// purgeable pages, which the system hands out on demand.
int? macAvailable(String vmStat) {
  final page = int.tryParse(RegExp(r'page size of (\d+) bytes').firstMatch(vmStat)?[1] ?? '');
  if (page == null) return null;
  int pages(String name) =>
      int.tryParse(RegExp('Pages $name:\\s+(\\d+)').firstMatch(vmStat)?[1] ?? '') ?? 0;
  return (pages('free') + pages('inactive') + pages('speculative') + pages('purgeable')) * page;
}

/// Memory available and in all, from Linux's `/proc/meminfo` (in kB there).
(int?, int?) linuxMemory(String meminfo) {
  int? kb(String name) =>
      int.tryParse(RegExp('^$name:\\s+(\\d+) kB', multiLine: true).firstMatch(meminfo)?[1] ?? '');
  final free = kb('MemAvailable'), total = kb('MemTotal');
  return (free == null ? null : free * 1024, total == null ? null : total * 1024);
}

/// Free and total of the disk `df -k` reports on its last line (1K blocks).
(int?, int?) dfFree(String df) {
  final lines = df.trim().split('\n');
  if (lines.length < 2) return (null, null);
  final cols = lines.last.trim().split(RegExp(r'\s+'));
  if (cols.length < 4) return (null, null);
  final total = int.tryParse(cols[1]), free = int.tryParse(cols[3]);
  return (free == null ? null : free * 1024, total == null ? null : total * 1024);
}

/// What a computer is short on, said plainly; null when it has room (or
/// nothing was measured). Short: under a tenth of its memory to be had, or
/// under 10 GB of disk.
String? shortOn(MachineLoad l) {
  final short = [
    if (l.memFree != null && l.memTotal != null && l.memFree! < l.memTotal! / 10) 'memory',
    if (l.diskFree != null && l.diskFree! < 10 * 1024 * 1024 * 1024) 'disk space',
  ];
  return short.isEmpty ? null : 'Short on ${short.join(' and ')}: agents there may slow or fail.';
}

/// "4.8 GB of 18 GB memory free · 12 GB disk free", from what was measured.
String loadLine(MachineLoad l) {
  String gb(int b) {
    final g = b / (1024 * 1024 * 1024);
    return '${g < 10 ? g.toStringAsFixed(1) : g.round()} GB';
  }

  return [
    if (l.memFree != null)
      '${gb(l.memFree!)}${l.memTotal == null ? '' : ' of ${gb(l.memTotal!)}'} memory free',
    if (l.diskFree != null) '${gb(l.diskFree!)} disk free',
  ].join(' · ');
}

/// The `origin` remote of the repository at [dir], without a trailing
/// ".git"; null when it has none.
Future<String?> originOf(String dir) async {
  final out = await _run('git', ['-C', dir, 'remote', 'get-url', 'origin']);
  final url = out?.trim();
  if (url == null || url.isEmpty) return null;
  return url.endsWith('.git') ? url.substring(0, url.length - 4) : url;
}
