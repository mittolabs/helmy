import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:record/record.dart';

import 'sherpa/online_recognizer.dart';
import 'sherpa/online_stream.dart';
import 'sherpa/sherpa_onnx_bindings.dart';
import 'sherpa/speaker_identification.dart';

/// Speech on Windows and Linux, which have no recognizer of their own to use:
/// sherpa-onnx, on this computer, with an English model that hears as it goes,
/// and the voice model the Mac uses to tell the person's voice from others
/// (WeSpeaker's VoxCeleb ResNet34-LM). Nothing leaves the computer but the one
/// download of the library and the models, each checked against its hash.
class LocalSpeech {
  LocalSpeech(this.folder);

  /// Where the library, the models and the person's voice are kept.
  final Directory folder;

  /// What is heard, as it is said; [last] when a pause ended it, with how much
  /// it sounded like the person.
  final _heard =
      StreamController<({String text, bool last, double? score, double seconds})>.broadcast();
  Stream<({String text, bool last, double? score, double seconds})> get heard => _heard.stream;

  /// A voice began after a pause; false when it stopped.
  final _speaking = StreamController<bool>.broadcast();
  Stream<bool> get speaking => _speaking.stream;

  /// How far the download has come, 0 to 1, while it is under way.
  final _progress = StreamController<double>.broadcast();
  Stream<double> get progress => _progress.stream;

  final _recorder = AudioRecorder();
  StreamSubscription<Uint8List>? _mic;
  SendPort? _to;
  Isolate? _isolate;
  StreamSubscription<Object?>? _from;

  static const version = '2.0.4';
  static const _asr =
      'https://huggingface.co/csukuangfj/sherpa-onnx-streaming-zipformer-en-2023-06-26/resolve/672fbf1b30579d6585301139bb363f42a0ad4a24';
  static const _release = 'https://github.com/k2-fsa/sherpa-onnx/releases/download';

  /// The library for this computer: its archive, and the archive's hash.
  static (String, String)? get _library {
    final arm = _isArm;
    if (Platform.isWindows) {
      return arm
          ? (
              'win-arm64-shared-MD-Release-lib',
              '3409100eb859c33ffb6922ccf274b312ba5b94621ffff09665776932a0dfb0a6',
            )
          : (
              'win-x64-shared-MD-Release-lib',
              '02b6a651f12fbddab0264a5cacc91a99507e591e0407de3c3a136495797bb838',
            );
    }
    if (Platform.isLinux) {
      return arm
          ? (
              'linux-aarch64-shared-cpu-lib',
              '1d2aa0aa974438cca101bb7cbf54995bf305ac0f6992d058f2b3fe29b5c2008c',
            )
          : (
              'linux-x64-shared-lib',
              'aa6c181dc00285bb56ad0c9d7dcce77e536d44e265f96cb87da29cc8761ab242',
            );
    }
    return null;
  }

  static bool get _isArm => Abi.current() == Abi.windowsArm64 || Abi.current() == Abi.linuxArm64;

  static const _models = [
    (
      'asr/encoder.int8.onnx',
      '$_asr/encoder-epoch-99-avg-1-chunk-16-left-128.int8.onnx',
      '563fde436d16cf7607cf408cd6b30909819d03162652ef389c2450ced3f45ac1',
      71083163,
    ),
    (
      'asr/decoder.int8.onnx',
      '$_asr/decoder-epoch-99-avg-1-chunk-16-left-128.int8.onnx',
      '98da299f471e38bb4e1a8df579b8cc9122d6039576a77e357b3c60f17dd83b02',
      1307236,
    ),
    (
      'asr/joiner.int8.onnx',
      '$_asr/joiner-epoch-99-avg-1-chunk-16-left-128.int8.onnx',
      'd944208d660d67c8d72cd2acaeac971fa5ceb8c80e76c1968148846fedd6e297',
      259335,
    ),
    (
      'asr/tokens.txt',
      '$_asr/tokens.txt',
      '49e3c2646595fd907228b3c6787069658f67b17377c60aeb8619c4551b2316fb',
      5048,
    ),
    (
      'voice/wespeaker_en_voxceleb_resnet34_LM.onnx',
      '$_release/speaker-recongition-models/wespeaker_en_voxceleb_resnet34_LM.onnx',
      'ce2c5db3fb2c438f1d58de35577c951bc27ea0d41ef74968de4a480a1a59e39b',
      26530589,
    ),
  ];

  String get _root => '${folder.path}${Platform.pathSeparator}sherpa-$version';
  String _at(String rel) => '$_root/$rel'.replaceAll('/', Platform.pathSeparator);

  /// Whether all of it is here, so starting needs no download.
  bool get ready =>
      _models.every((m) => File(_at(m.$1)).existsSync()) && File(_libFile).existsSync();

  String get _libDir => _at('lib');
  String get _libFile =>
      Platform.isWindows ? '$_libDir\\sherpa-onnx-c-api.dll' : '$_libDir/libsherpa-onnx-c-api.so';

  /// Downloads what is missing, checking each against its hash. Why it could
  /// not, or null.
  Future<String?> fetch() async {
    final lib = _library;
    if (lib == null) return 'Speech is not available on this computer.';
    final missing = [
      for (final m in _models)
        if (!File(_at(m.$1)).existsSync()) m,
    ];
    final total =
        missing.fold<int>(0, (s, m) => s + m.$4) + (File(_libFile).existsSync() ? 0 : 8000000);
    var done = 0;
    void moved(int n) {
      done += n;
      if (total > 0) _progress.add((done / total).clamp(0, 1));
    }

    try {
      if (!File(_libFile).existsSync()) {
        final archive = File(_at('lib.tar.bz2'));
        await _download(
          '$_release/v$version/sherpa-onnx-v$version-${lib.$1}.tar.bz2',
          archive,
          lib.$2,
          moved,
        );
        await Directory(_libDir).create(recursive: true);
        final tmp = Directory(_at('unpack'));
        await tmp.create(recursive: true);
        // Windows 10 and later have tar too.
        final r = await Process.run('tar', ['-xjf', archive.path, '-C', tmp.path]);
        if (r.exitCode != 0) return 'The speech library could not be unpacked: ${r.stderr}';
        for (final f in tmp.listSync(recursive: true).whereType<File>()) {
          final name = f.uri.pathSegments.last;
          if (name.endsWith('.dll') || name.contains('.so')) {
            await f.copy('$_libDir${Platform.pathSeparator}$name');
          }
        }
        await tmp.delete(recursive: true);
        await archive.delete();
      }
      for (final m in missing) {
        await _download(m.$2, File(_at(m.$1)), m.$3, moved);
      }
      _progress.add(1);
      return null;
    } on Object catch (e) {
      return 'The speech model could not be downloaded: $e';
    }
  }

  static Future<void> _download(
    String url,
    File to,
    String sha256,
    void Function(int) moved,
  ) async {
    await to.parent.create(recursive: true);
    final part = File('${to.path}.part');
    final client = HttpClient();
    try {
      final res = await (await client.getUrl(Uri.parse(url))).close();
      if (res.statusCode != 200) throw HttpException('${res.statusCode} for $url');
      final sink = part.openWrite();
      final hash = Sha256().newHashSink();
      await for (final chunk in res) {
        sink.add(chunk);
        hash.add(chunk);
        moved(chunk.length);
      }
      await sink.close();
      hash.close();
      final got = (await hash.hash()).bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      if (got != sha256) {
        await part.delete();
        throw StateError(
          '${to.uri.pathSegments.last} was not the file expected (its hash differs)',
        );
      }
      await part.rename(to.path);
    } finally {
      client.close();
    }
  }

  // The person's voice.

  File get _printFile => File(_at('voice/you.json'));

  /// The person's voice, as the model hears it: null until learned.
  Float32List? get print {
    try {
      final j = jsonDecode(_printFile.readAsStringSync()) as Map;
      return Float32List.fromList([for (final v in j['embedding'] as List) (v as num).toDouble()]);
    } on Object {
      return null;
    }
  }

  Map<String, Object?> about() {
    try {
      final j = jsonDecode(_printFile.readAsStringSync()) as Map;
      return {'known': true, 'at': j['at'], 'seconds': j['seconds']};
    } on Object {
      return {'known': false};
    }
  }

  void forget() {
    if (_printFile.existsSync()) _printFile.deleteSync();
    _to?.send(('print', null));
  }

  final _recording = <Float32List>[];
  bool _record = false;

  /// Starts keeping what is heard, to learn the voice from.
  void recordVoice() {
    _recording.clear();
    _record = true;
  }

  /// Learns the voice from what was kept: null, or why not.
  Future<String?> learnVoice() async {
    _record = false;
    final n = _recording.fold<int>(0, (s, b) => s + b.length);
    if (n < 16000 * 8) {
      return 'That was too short to learn your voice from: read for at least ten seconds.';
    }
    final all = Float32List(n);
    var at = 0;
    for (final b in _recording) {
      all.setAll(at, b);
      at += b.length;
    }
    _recording.clear();
    final to = _to;
    if (to == null) return 'Listening has to be on to learn your voice.';
    final back = ReceivePort();
    to.send(('embed', TransferableTypedData.fromList([all]), back.sendPort));
    final e = await back.first;
    if (e is! TransferableTypedData) return 'Your voice could not be learned: $e';
    final emb = e.materialize().asFloat32List();
    await _printFile.parent.create(recursive: true);
    await _printFile.writeAsString(
      jsonEncode({
        'embedding': emb,
        'at': DateTime.now().millisecondsSinceEpoch,
        'seconds': n / 16000,
      }),
    );
    to.send(('print', TransferableTypedData.fromList([emb])));
    return null;
  }

  // Listening.

  bool get listening => _mic != null;

  /// Starts: null, or why it could not.
  Future<String?> listen() async {
    if (listening) return null;
    if (!ready) {
      final why = await fetch();
      if (why != null) return why;
    }
    if (!await _recorder.hasPermission()) {
      return Platform.isWindows
          ? 'Helmy may not use the microphone. Allow it in Settings, Privacy & security, Microphone.'
          : 'Helmy could not use the microphone.';
    }
    final started = ReceivePort();
    _isolate = await Isolate.spawn(_run, (
      started.sendPort,
      _libDir,
      _at('asr/encoder.int8.onnx'),
      _at('asr/decoder.int8.onnx'),
      _at('asr/joiner.int8.onnx'),
      _at('asr/tokens.txt'),
      _at('voice/wespeaker_en_voxceleb_resnet34_LM.onnx'),
      print == null ? null : TransferableTypedData.fromList([print!]),
    ), debugName: 'speech');
    final events = started.asBroadcastStream();
    final first = await events.first;
    if (first is String) {
      _isolate?.kill();
      _isolate = null;
      return 'Speech could not start: $first';
    }
    _to = first as SendPort;
    _from = events.listen((m) {
      switch (m) {
        case (
          'words',
          final String text,
          final bool last,
          final double? score,
          final double seconds,
        ):
          _heard.add((text: text, last: last, score: score, seconds: seconds));
        case ('speaking', final bool on):
          _speaking.add(on);
      }
    });
    try {
      final stream = await _recorder.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: 16000,
          numChannels: 1,
          // What this computer plays is taken out where the system can (PipeWire).
          echoCancel: true,
          noiseSuppress: true,
        ),
      );
      _mic = stream.listen((bytes) {
        final pcm = bytes.buffer.asInt16List(bytes.offsetInBytes, bytes.lengthInBytes ~/ 2);
        final f = Float32List(pcm.length);
        for (var i = 0; i < pcm.length; i++) {
          f[i] = pcm[i] / 32768;
        }
        if (_record) _recording.add(f);
        _to?.send(('audio', TransferableTypedData.fromList([f])));
      });
    } on Object catch (e) {
      await stop();
      return 'The microphone could not be started: $e';
    }
    return null;
  }

  /// Ends the sentence being said now, as a pause would.
  void settle() => _to?.send(('settle',));

  Future<void> stop() async {
    await _mic?.cancel();
    _mic = null;
    try {
      await _recorder.stop();
    } on Object {
      // Not started.
    }
    _to?.send(('stop',));
    await _from?.cancel();
    _from = null;
    _to = null;
    _isolate = null;
  }

  // The isolate that hears.

  /// The isolate's own start, for trying it with a library and models at hand.
  @visibleForTesting
  static const hear = _run;

  static Future<void> _run(
    (SendPort, String, String, String, String, String, String, TransferableTypedData?) a,
  ) async {
    final (back, lib, encoder, decoder, joiner, tokens, voiceModel, printData) = a;
    final OnlineRecognizer rec;
    final SpeakerEmbeddingExtractor voice;
    try {
      if (Platform.isWindows) {
        // Found by name once loaded: a DLL's own folder is not searched for what it needs.
        DynamicLibrary.open('$lib\\onnxruntime.dll');
        SherpaOnnxBindings.init(DynamicLibrary.open('$lib\\sherpa-onnx-c-api.dll'));
      } else {
        final ext = Platform.isMacOS ? 'dylib' : 'so';
        SherpaOnnxBindings.init(DynamicLibrary.open('$lib/libsherpa-onnx-c-api.$ext'));
      }
      rec = OnlineRecognizer(
        OnlineRecognizerConfig(
          model: OnlineModelConfig(
            transducer: OnlineTransducerModelConfig(
              encoder: encoder,
              decoder: decoder,
              joiner: joiner,
            ),
            tokens: tokens,
            numThreads: 2,
            debug: false,
          ),
          // A second of quiet after words ends a sentence.
          rule2MinTrailingSilence: 1.0,
        ),
      );
      voice = SpeakerEmbeddingExtractor(
        config: SpeakerEmbeddingExtractorConfig(model: voiceModel, numThreads: 1, debug: false),
      );
    } on Object catch (e) {
      back.send('$e');
      return;
    }
    final port = ReceivePort();
    back.send(port.sendPort);
    var you = printData?.materialize().asFloat32List();
    var stream = rec.createStream();
    var said = '';
    // The sound of the sentence being said, for whose voice it was.
    final sentence = <Float32List>[];
    // How loud the room is when no one speaks, and whether a voice is over it.
    var floor = 0.01;
    var on = false;
    var quietFor = 0;

    double? scoreOf(List<Float32List> parts) {
      if (you == null) return null;
      final n = parts.fold<int>(0, (s, b) => s + b.length);
      if (n < 8000) return null;
      final s = voice.createStream();
      for (final p in parts) {
        s.acceptWaveform(samples: p, sampleRate: 16000);
      }
      s.inputFinished();
      if (!voice.isReady(s)) {
        s.free();
        return null;
      }
      final e = voice.compute(s);
      s.free();
      return _cosine(e, you);
    }

    void end() {
      final text = _sentence(said);
      if (text.isNotEmpty) {
        final seconds = sentence.fold<int>(0, (s, b) => s + b.length) / 16000;
        back.send(('words', text, true, scoreOf(sentence), seconds));
      }
      said = '';
      sentence.clear();
      rec.reset(stream);
    }

    await for (final m in port) {
      switch (m) {
        case ('audio', final TransferableTypedData data):
          final f = data.materialize().asFloat32List();
          // A voice stands out over the room: the quietest it has been lately.
          var sum = 0.0;
          for (final v in f) {
            sum += v * v;
          }
          final level = math.sqrt(sum / math.max(1, f.length));
          floor = level < floor ? level : floor * 0.995 + level * 0.005;
          final loud = level > math.max(floor * 3.5, 0.006);
          if (loud && !on) {
            on = true;
            back.send(('speaking', true));
          }
          quietFor = loud ? 0 : quietFor + f.length;
          if (on && quietFor > 16000 * 0.7) {
            on = false;
            back.send(('speaking', false));
          }
          sentence.add(f);
          // A minute at most: a sentence that long is not one.
          while (sentence.length > 1000) {
            sentence.removeAt(0);
          }
          stream.acceptWaveform(samples: f, sampleRate: 16000);
          while (rec.isReady(stream)) {
            rec.decode(stream);
          }
          final now = rec.getResult(stream).text.trim();
          if (now.isNotEmpty && now != said) {
            said = now;
            back.send(('words', _sentence(said), false, null, 0.0));
          }
          if (rec.isEndpoint(stream)) {
            if (said.isEmpty) {
              sentence.clear();
              rec.reset(stream);
            } else {
              end();
            }
          }
        case ('settle',):
          end();
        case ('print', final TransferableTypedData? p):
          you = p?.materialize().asFloat32List();
        case ('embed', final TransferableTypedData data, final SendPort reply):
          final s = voice.createStream();
          s.acceptWaveform(samples: data.materialize().asFloat32List(), sampleRate: 16000);
          s.inputFinished();
          if (voice.isReady(s)) {
            reply.send(TransferableTypedData.fromList([voice.compute(s)]));
          } else {
            reply.send('too little speech');
          }
          s.free();
        case ('stop',):
          stream.free();
          rec.free();
          voice.free();
          port.close();
          Isolate.exit();
      }
    }
  }

  static double _cosine(Float32List a, Float32List b) {
    var dot = 0.0, na = 0.0, nb = 0.0;
    for (var i = 0; i < math.min(a.length, b.length); i++) {
      dot += a[i] * b[i];
      na += a[i] * a[i];
      nb += b[i] * b[i];
    }
    return na == 0 || nb == 0 ? 0 : dot / math.sqrt(na * nb);
  }

  /// The model hears in capitals and without stops: as a person writes it.
  static String _sentence(String heard) {
    final s = heard
        .trim()
        .toLowerCase()
        // The model splits a few words it knows only in halves.
        .replaceAllMapped(RegExp(r'\bto (day|morrow|night|gether)\b'), (m) => 'to${m[1]}')
        .replaceAllMapped(RegExp(r"\bi\b('[a-z]+)?"), (m) => 'I${m[1] ?? ''}');
    return s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
  }

  /// For tests: how a heard line is written.
  static String asWritten(String heard) => _sentence(heard);
}

/// [OnlineStream] is used by the isolate only; kept here so its import is plain.
typedef SpeechStream = OnlineStream;
