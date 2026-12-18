import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:dbus/dbus.dart';
import 'package:ffi/ffi.dart';
import 'package:image/image.dart' as img;
import 'package:win32/win32.dart';

import '../../../../domain/hands.dart';
import '../../mac/mac_control.dart';
import '../hands_driver.dart';
import '../linux/linux_input.dart';

/// Pictures of the screen on Windows and Linux, in the screen's own pixels:
/// GDI on Windows; X11 where the session is X11, else the desktop portal's
/// Screenshot (Wayland), which may ask the person once.
class DesktopShots {
  /// The whole screen, or [box] on it, at most [maxWidth] wide.
  static Future<MacShot> shot({int maxWidth = 1280, double quality = .7, Box? box}) async {
    final raw = Platform.isWindows
        ? _windows(box)
        : LinuxInput.isWayland
        ? await _portal(box)
        : _x11(box);
    return Isolate.run(() => _encode(raw, maxWidth, quality));
  }

  /// The main screen's size, in its pixels.
  static ({double width, double height}) size() {
    if (Platform.isWindows) {
      return (
        width: GetSystemMetrics(SM_CXSCREEN).toDouble(),
        height: GetSystemMetrics(SM_CYSCREEN).toDouble(),
      );
    }
    final x = _X11.instance;
    if (x != null) return (width: x.width.toDouble(), height: x.height.toDouble());
    return _lastPortalSize ?? (width: 1920.0, height: 1080.0);
  }

  static ({double width, double height})? _lastPortalSize;

  static MacShot _encode(_Raw r, int maxWidth, double quality) {
    var image = r.png != null
        ? img.decodePng(r.png!)!
        : img.Image.fromBytes(
            width: r.width,
            height: r.height,
            bytes: r.bgra!.buffer,
            rowStride: r.stride,
            numChannels: 4,
            order: img.ChannelOrder.bgra,
          );
    if (r.png != null && r.crop != null) {
      final c = r.crop!;
      image = img.copyCrop(
        image,
        x: c.x.round(),
        y: c.y.round(),
        width: c.w.round(),
        height: c.h.round(),
      );
    }
    if (image.width > maxWidth) {
      image = img.copyResize(image, width: maxWidth, interpolation: img.Interpolation.average);
    }
    return (
      jpeg: img.encodeJpg(image, quality: (quality * 100).round()),
      width: image.width,
      height: image.height,
    );
  }

  // Windows.

  static _Raw _windows(Box? box) {
    final x = box?.x.round() ?? 0, y = box?.y.round() ?? 0;
    final w = box?.w.round() ?? GetSystemMetrics(SM_CXSCREEN),
        h = box?.h.round() ?? GetSystemMetrics(SM_CYSCREEN);
    final screen = GetDC(null);
    final mem = CreateCompatibleDC(screen);
    final bitmap = CreateCompatibleBitmap(screen, w, h);
    final old = SelectObject(mem, HGDIOBJ(bitmap));
    final info = calloc<BITMAPINFO>();
    final bytes = calloc<Uint8>(w * h * 4);
    try {
      // CAPTUREBLT: windows drawn over others (menus) are in it too.
      BitBlt(mem, 0, 0, w, h, screen, x, y, SRCCOPY | CAPTUREBLT);
      info.ref.bmiHeader
        ..biSize = sizeOf<BITMAPINFOHEADER>()
        ..biWidth = w
        // Negative: top row first.
        ..biHeight = -h
        ..biPlanes = 1
        ..biBitCount = 32
        ..biCompression = BI_RGB;
      GetDIBits(mem, bitmap, 0, h, bytes, info, DIB_RGB_COLORS);
      return _Raw(
        width: w,
        height: h,
        stride: w * 4,
        bgra: Uint8List.fromList(bytes.asTypedList(w * h * 4)),
      );
    } finally {
      SelectObject(mem, old);
      DeleteObject(HGDIOBJ(bitmap));
      DeleteDC(mem);
      ReleaseDC(null, screen);
      calloc
        ..free(info)
        ..free(bytes);
    }
  }

  // X11.

  static _Raw _x11(Box? box) {
    final x = _X11.instance;
    if (x == null) {
      throw const HandsTrouble('Helmy could not reach the display (X11) to take a picture.');
    }
    return x.grab(box);
  }

  // Wayland.

  static Future<_Raw> _portal(Box? box) async {
    final bus = DBusClient.session();
    try {
      await bus.callMethod(
        destination: 'org.freedesktop.DBus',
        path: DBusObjectPath('/org/freedesktop/DBus'),
        interface: 'org.freedesktop.DBus',
        name: 'GetId',
      );
      final token = 'helmyshot${DateTime.now().microsecondsSinceEpoch}';
      final sender = bus.uniqueName.substring(1).replaceAll('.', '_');
      final handle = DBusObjectPath('/org/freedesktop/portal/desktop/request/$sender/$token');
      final response = DBusSignalStream(
        bus,
        interface: 'org.freedesktop.portal.Request',
        name: 'Response',
        path: handle,
      ).first;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await bus.callMethod(
        destination: 'org.freedesktop.portal.Desktop',
        path: DBusObjectPath('/org/freedesktop/portal/desktop'),
        interface: 'org.freedesktop.portal.Screenshot',
        name: 'Screenshot',
        values: [
          const DBusString(''),
          DBusDict.stringVariant({
            'handle_token': DBusString(token),
            'interactive': const DBusBoolean(false),
          }),
        ],
      );
      final r = await response.timeout(const Duration(minutes: 1));
      if (r.values[0].asUint32() != 0) {
        throw const HandsTrouble(
          'Taking a picture of the screen was not allowed. Allow Helmy to take screenshots, and look again.',
          code: 'record',
        );
      }
      final uri = r.values[1].asStringVariantDict()['uri']!.asString();
      final file = File.fromUri(Uri.parse(uri));
      final png = await file.readAsBytes();
      unawaited(file.delete().then((_) {}, onError: (_) {}));
      final decoded = img.PngDecoder().startDecode(png);
      if (decoded != null) {
        _lastPortalSize = (width: decoded.width.toDouble(), height: decoded.height.toDouble());
      }
      return _Raw(
        width: decoded?.width ?? 0,
        height: decoded?.height ?? 0,
        stride: 0,
        png: png,
        crop: box,
      );
    } finally {
      await bus.close();
    }
  }
}

/// A picture as it was taken: raw rows, or a PNG and the part of it wanted.
class _Raw {
  _Raw({
    required this.width,
    required this.height,
    required this.stride,
    this.bgra,
    this.png,
    this.crop,
  });
  final int width, height, stride;
  final Uint8List? bgra, png;
  final Box? crop;
}

final class _Display extends Opaque {}

/// The parts of Xlib pictures need.
class _X11 {
  _X11._(this._lib, this._d);

  static final _X11? instance = () {
    try {
      final lib = DynamicLibrary.open('libX11.so.6');
      final open = lib
          .lookupFunction<
            Pointer<_Display> Function(Pointer<Utf8>),
            Pointer<_Display> Function(Pointer<Utf8>)
          >('XOpenDisplay');
      final d = open(nullptr);
      return d == nullptr ? null : _X11._(lib, d);
    } on Object {
      return null;
    }
  }();

  final DynamicLibrary _lib;
  final Pointer<_Display> _d;

  late final _screen = _lib
      .lookupFunction<Int32 Function(Pointer<_Display>), int Function(Pointer<_Display>)>(
        'XDefaultScreen',
      )(_d);
  late final _root = _lib
      .lookupFunction<
        UnsignedLong Function(Pointer<_Display>, Int32),
        int Function(Pointer<_Display>, int)
      >('XRootWindow')(_d, _screen);
  late final int width = _lib
      .lookupFunction<
        Int32 Function(Pointer<_Display>, Int32),
        int Function(Pointer<_Display>, int)
      >('XDisplayWidth')(_d, _screen);
  late final int height = _lib
      .lookupFunction<
        Int32 Function(Pointer<_Display>, Int32),
        int Function(Pointer<_Display>, int)
      >('XDisplayHeight')(_d, _screen);
  late final _getImage = _lib
      .lookupFunction<
        Pointer<Uint8> Function(
          Pointer<_Display>,
          UnsignedLong,
          Int32,
          Int32,
          Uint32,
          Uint32,
          UnsignedLong,
          Int32,
        ),
        Pointer<Uint8> Function(Pointer<_Display>, int, int, int, int, int, int, int)
      >('XGetImage');

  _Raw grab(Box? box) {
    final x = box?.x.round() ?? 0, y = box?.y.round() ?? 0;
    final w = box?.w.round() ?? width, h = box?.h.round() ?? height;
    // AllPlanes, ZPixmap.
    final image = _getImage(_d, _root, x, y, w, h, -1, 2);
    if (image == nullptr) throw const HandsTrouble('The screen could not be read.');
    try {
      // XImage: width, height, xoffset, format (ints), then data (a pointer);
      // bytes_per_line at 44, bits_per_pixel at 48; destroy_image at 96.
      final data = image.cast<Pointer<Uint8>>()[2];
      final stride = image.cast<Int32>()[11];
      final bpp = image.cast<Int32>()[12];
      if (bpp != 32) throw const HandsTrouble('The screen is in a format Helmy cannot read.');
      return _Raw(
        width: w,
        height: h,
        stride: stride,
        bgra: Uint8List.fromList(data.asTypedList(stride * h)),
      );
    } finally {
      final destroy = image.cast<Pointer<NativeFunction<Int32 Function(Pointer<Uint8>)>>>()[12];
      destroy.asFunction<int Function(Pointer<Uint8>)>()(image);
    }
  }
}
