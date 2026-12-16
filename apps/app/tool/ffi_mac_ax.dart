import 'dart:io';

import 'package:ffigen/ffigen.dart';

/// Writes the Dart for the C that Hands calls on a Mac: reading a window's
/// controls (AXUIElement) and posting input (CGEvent). Needs Xcode.
///
///     fvm dart run tool/ffi_mac_ax.dart
Future<void> main() async {
  final root = Platform.script.resolve('../');
  const sdk =
      '/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk';
  const frameworks = '$sdk/System/Library/Frameworks';
  const functions = {
    'AXIsProcessTrusted',
    'AXUIElementCreateApplication',
    'AXUIElementCopyAttributeValue',
    'AXUIElementCopyMultipleAttributeValues',
    'AXUIElementCopyActionNames',
    'AXUIElementIsAttributeSettable',
    'AXUIElementSetAttributeValue',
    'AXUIElementPerformAction',
    'AXUIElementSetMessagingTimeout',
    'AXUIElementGetTypeID',
    'AXValueGetType',
    'AXValueGetValue',
    'AXValueGetTypeID',
    'CFRelease',
    'CFRetain',
    'CFEqual',
    'CFHash',
    'CFGetTypeID',
    'CFStringGetTypeID',
    'CFStringGetLength',
    'CFStringGetCharacters',
    'CFStringCreateWithCharacters',
    'CFBooleanGetTypeID',
    'CFBooleanGetValue',
    'CFNumberGetTypeID',
    'CFNumberGetValue',
    'CFArrayGetTypeID',
    'CFArrayGetCount',
    'CFArrayGetValueAtIndex',
    'CFArrayCreate',
    'CFDictionaryGetValue',
    'CGWindowListCopyWindowInfo',
    'CGEventCreateMouseEvent',
    'CGEventCreateKeyboardEvent',
    'CGEventKeyboardSetUnicodeString',
    'CGEventSetIntegerValueField',
    'CGEventSetFlags',
    'CGEventPost',
    'CGEventPostToPid',
    'CGEventCreateScrollWheelEvent2',
  };
  final out = root.resolve('lib/data/services/hands/mac/mac_ax.g.dart');
  await FfiGenerator(
    input: Input(
      entryPoints: [
        Uri.file('$frameworks/ApplicationServices.framework/Headers/ApplicationServices.h'),
      ],
      compilerOptions: ['-isysroot', sdk, '-F$frameworks'],
      ignoreSourceErrors: true,
    ),
    output: Output(
      dart: DartOutput(path: out),
      style: const DynamicLibraryBindings(
        wrapperName: 'MacAx',
        wrapperDocComment: 'ApplicationServices, for Hands.',
      ),
      commentType: const CommentType.none(),
      preamble: '// Made by tool/ffi_mac_ax.dart. Do not edit.\n// ignore_for_file: type=lint, unused_element, unused_field\n',
    ),
    visitors: [
      Visitor(
        func: (node) {
          if (functions.contains(node.originalName)) node.isIncluded = true;
        },
        global: (node) {
          if (node.originalName == 'kCFBooleanTrue' ||
              node.originalName == 'kCFTypeArrayCallBacks') {
            node.isIncluded = true;
          }
        },
        enumClass: (node) => node.style = EnumStyle.intConstants,
      ),
    ],
  ).generate();
  // FFIgen takes CFString and CGPoint from package:objective_c, whose build
  // hook every desktop would then run. Two small types: written here instead.
  final file = File.fromUri(out);
  final text = file
      .readAsStringSync()
      .replaceAll(RegExp(r"import 'package:objective_c[^;]*;\n"), '')
      .replaceAll(RegExp(r'const _.objcVersionCheck = [^;]*;\n'), '')
      .replaceAll('objc.', '');
  file.writeAsStringSync('''$text
final class CFString extends ffi.Opaque {}

final class CGPoint extends ffi.Struct {
  @ffi.Double()
  external double x;

  @ffi.Double()
  external double y;
}
''');
  await Process.run(Platform.resolvedExecutable, ['format', file.path]);
}
