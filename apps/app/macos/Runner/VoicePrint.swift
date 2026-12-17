import AVFoundation
import CoreML
import CryptoKit

/// Whose voice a sentence is in. A small model turns a few seconds of speech
/// into 256 numbers; the person's own, learned once from half a minute of
/// reading, is compared with each sentence Hands hears. Nothing leaves the Mac
/// but the one download of the model.
///
/// The model: WeSpeaker's VoxCeleb ResNet34-LM, through pyannote, converted to
/// Core ML by Fluid Inference (wespeaker_v2, 8-bit weights), CC-BY-4.0. See
/// CREDITS.md.
///
/// Measured 2026-12-16 on a cloned voice against ten others: its own pieces of
/// one second scored 0.40 to 0.69, of two seconds 0.66 to 0.83; the others at
/// most 0.18. About 45 ms a sentence, on the processor (on the Neural Engine
/// it gave only NaN).
final class VoicePrint {
  static let shared = VoicePrint()

  /// At or above: the person. Below: someone, or something, else.
  static let sameAt: Float = 0.3

  private static let revision = "7eab74f3463c736418d0eb10296261ae581146c9"
  private static let files: [(String, String)] = [
    ("coremldata.bin", "6feb2472a71fa9d8a84020c85206138a4f6261c565c9884bf518d59dd5838da7"),
    ("model.mil", "2850f775d6ba659f01f616fed77ce6a45a25de3eb7e4bf3a4b07b658be4e13dd"),
    ("weights/weight.bin", "34004f6798d35cad7071e2fdc67e63faaa782f53697e1cb49bcb452cf81ae151"),
    ("analytics/coremldata.bin", "d2b1fcde6121aea3ff0e14c1dc50d09dacb0314a2e89156353c31804230a422f"),
  ]

  private static var folder: URL {
    let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    return base.appendingPathComponent("com.mittolabs.helmy/voice", isDirectory: true)
  }
  private static var modelDir: URL { folder.appendingPathComponent("wespeaker_v2.mlmodelc", isDirectory: true) }
  private static var printFile: URL { folder.appendingPathComponent("print.json") }

  private let queue = DispatchQueue(label: "helmy.voice", qos: .userInitiated)
  private var model: MLModel?

  /// The person's voice, and from how many seconds of it.
  private struct Saved: Codable {
    var vector: [Float]
    var seconds: Double
    var learnedAt: Date
  }
  private let saved = Locked<Saved?>(nil)

  private init() {
    if let d = try? Data(contentsOf: VoicePrint.printFile),
       let s = try? JSONDecoder().decode(Saved.self, from: d), s.vector.count == 256 {
      saved.withLock { $0 = s }
    }
  }

  var known: Bool { saved.withLock { $0 != nil } }

  /// For Settings: whether it knows the voice, since when, from how much.
  var about: [String: Any] {
    guard let s = saved.withLock({ $0 }) else { return ["known": false] }
    return ["known": true, "at": s.learnedAt.timeIntervalSince1970 * 1000, "seconds": s.seconds]
  }

  func forget() {
    saved.withLock { $0 = nil }
    try? FileManager.default.removeItem(at: VoicePrint.printFile)
  }

  // The model.

  /// Fetches the model once (7.7 MB), each file checked against its hash.
  private func fetch() throws {
    let fm = FileManager.default
    let ok = VoicePrint.files.allSatisfy { fm.fileExists(atPath: VoicePrint.modelDir.appendingPathComponent($0.0).path) }
    if ok { return }
    let part = VoicePrint.folder.appendingPathComponent("part-\(UUID().uuidString)", isDirectory: true)
    defer { try? fm.removeItem(at: part) }
    for (name, hash) in VoicePrint.files {
      let url = URL(string: "https://huggingface.co/FluidInference/speaker-diarization-coreml/resolve/\(VoicePrint.revision)/wespeaker_v2.mlmodelc/\(name)")!
      let data = try Data(contentsOf: url)
      let got = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
      guard got == hash else {
        throw NSError(domain: "helmy.voice", code: 1, userInfo: [NSLocalizedDescriptionKey: "The voice model did not arrive whole. Try again."])
      }
      let to = part.appendingPathComponent(name)
      try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
      try data.write(to: to)
    }
    try? fm.removeItem(at: VoicePrint.modelDir)
    try fm.createDirectory(at: VoicePrint.folder, withIntermediateDirectories: true)
    try fm.moveItem(at: part, to: VoicePrint.modelDir)
  }

  private func loaded() throws -> MLModel {
    if let model { return model }
    try fetch()
    let c = MLModelConfiguration()
    c.computeUnits = .cpuOnly
    let m = try MLModel(contentsOf: VoicePrint.modelDir, configuration: c)
    model = m
    return m
  }

  /// 16 kHz mono, up to ten seconds, repeated to fill ten as Fluid Inference's
  /// own code does: padded with silence, every voice came out the same.
  private func embed(_ x: [Float]) throws -> [Float] {
    let m = try loaded()
    let wave = try MLMultiArray(shape: [3, 160_000], dataType: .float32)
    let mask = try MLMultiArray(shape: [3, 589], dataType: .float32)
    let w = wave.dataPointer.assumingMemoryBound(to: Float.self)
    let k = mask.dataPointer.assumingMemoryBound(to: Float.self)
    w.update(repeating: 0, count: 3 * 160_000)
    k.update(repeating: 0, count: 3 * 589)
    let n = min(x.count, 160_000)
    for i in 0..<160_000 { w[i] = x[i % n] }
    for i in 0..<589 { k[i] = 1 }
    let out = try m.prediction(from: MLDictionaryFeatureProvider(dictionary: ["waveform": wave, "mask": mask]))
    guard let e = out.featureValue(for: "embedding")?.multiArrayValue else {
      throw NSError(domain: "helmy.voice", code: 2, userInfo: [NSLocalizedDescriptionKey: "No answer from the voice model."])
    }
    let p = e.dataPointer.assumingMemoryBound(to: Float.self)
    return VoicePrint.unit((0..<256).map { p[$0] })
  }

  private static func unit(_ v: [Float]) -> [Float] {
    let n = sqrt(v.reduce(0) { $0 + $1 * $1 })
    return n > 0 ? v.map { $0 / n } : v
  }

  private static func same(_ a: [Float], _ b: [Float]) -> Float { zip(a, b).reduce(0) { $0 + $1.0 * $1.1 } }

  /// Only the parts of [x] with a voice in them: louder than the room by
  /// 10 dB, or within 25 dB of the loudest. A sentence said without a pause
  /// has no room in it, and was once all cut away.
  private static func voiced(_ x: [Float]) -> [Float] {
    let step = 1600
    var parts: [(Int, Float)] = []
    var i = 0
    while i + step <= x.count {
      var s: Float = 0
      for j in i..<(i + step) where x[j].isFinite { s += x[j] * x[j] }
      parts.append((i, 10 * log10(s / Float(step) + 1e-12)))
      i += step
    }
    let levels = parts.map { $0.1 }.sorted()
    guard let floor = levels.dropFirst(parts.count / 10).first, let loudest = levels.last else { return x }
    let over = min(floor + 10, loudest - 25)
    var out: [Float] = []
    for (at, db) in parts where db > over { out.append(contentsOf: x[at..<(at + step)]) }
    return out
  }

  // Learning and checking.

  /// Learns the voice in [x] (16 kHz, half a minute or so of the person
  /// reading), and keeps it. Says why not, or nil.
  func learn(_ x: [Float], _ done: @escaping (String?) -> Void) {
    queue.async {
      let speech = VoicePrint.voiced(x)
      let seconds = Double(speech.count) / 16_000
      guard seconds >= 12 else {
        return DispatchQueue.main.async { done("That was \(Int(seconds)) seconds of speech. Read for a little longer.") }
      }
      do {
        var sum = [Float](repeating: 0, count: 256)
        var i = 0
        while i + 48_000 <= speech.count {
          sum = zip(sum, try self.embed(Array(speech[i..<(i + 48_000)]))).map(+)
          i += 48_000
        }
        let s = Saved(vector: VoicePrint.unit(sum), seconds: seconds, learnedAt: Date())
        try FileManager.default.createDirectory(at: VoicePrint.folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(s).write(to: VoicePrint.printFile)
        self.saved.withLock { $0 = s }
        DispatchQueue.main.async { done(nil) }
      } catch {
        DispatchQueue.main.async { done(error.localizedDescription) }
      }
    }
  }

  /// The last sentences checked, to learn from when the person says one of
  /// them was theirs after all.
  private var recent: [(Int, [Float])] = []
  private var next = 0

  /// How much [x] (16 kHz mono) sounds like the person, with an id to [confirm] and the
  /// seconds of speech it was judged on: nil when the voice is not known yet, or there is
  /// under 0.6 s of speech.
  ///
  /// Short sentences are scored too, but read differently (HandsRepository): measured on
  /// 2026-12-16, no other voice reached 0.3 even at 0.6 s (0 of 40), while the person's own
  /// pieces fell under it 32 of 100 times at 0.6 s, 18 of 81 at 1 s, 10 of 68 at 1.5 s
  /// ("What are you doing?" scored 0.05). So a high short score is the person; a low one
  /// is not sure. About 42 ms a check.
  func check(_ x: [Float], _ done: @escaping (Float?, Int?, Double) -> Void) {
    guard let mine = saved.withLock({ $0?.vector }) else { return done(nil, nil, 0) }
    queue.async {
      let speech = VoicePrint.voiced(x)
      let seconds = Double(speech.count) / 16_000
      guard speech.count >= 9_600, let e = try? self.embed(speech) else {
        return DispatchQueue.main.async { done(nil, nil, seconds) }
      }
      let score = VoicePrint.same(e, mine)
      self.next += 1
      let id = self.next
      self.recent = (self.recent + [(id, e)]).suffix(20)
      // A sure one, two seconds or more, keeps it up to date: voices change
      // over a day, and with the room.
      if score >= 0.5, speech.count >= 32_000 { self.fold(e, weight: 0.02) }
      DispatchQueue.main.async { done(score, id, seconds) }
    }
  }

  /// The sentence [id] was the person's after all.
  func confirm(_ id: Int) {
    queue.async {
      guard let e = self.recent.first(where: { $0.0 == id })?.1 else { return }
      self.fold(e, weight: 0.1)
    }
  }

  private func fold(_ e: [Float], weight: Float) {
    guard var s = saved.withLock({ $0 }) else { return }
    s.vector = VoicePrint.unit(zip(s.vector, e).map { $0 * (1 - weight) + $1 * weight })
    let kept = s
    saved.withLock { $0 = kept }
    try? JSONEncoder().encode(kept).write(to: VoicePrint.printFile)
  }
}

/// The last half minute of what the microphone heard, at 16 kHz mono, for
/// telling whose voice a sentence was in. Written from the audio thread.
final class HeardSound {
  private struct State { var samples: [Float] = []; var total = 0 }
  private let state = Locked(State())
  private let keep = 16_000 * 30
  private var converter: AVAudioConverter?
  private let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!

  /// How many samples it has had, ever: a place in the sound.
  var now: Int { state.withLock { $0.total } }

  func clear() { state.withLock { $0 = State() } }

  func append(_ buffer: AVAudioPCMBuffer) {
    if converter?.inputFormat != buffer.format {
      converter = AVAudioConverter(from: buffer.format, to: format)
    }
    let room = AVAudioFrameCount(Double(buffer.frameLength) * 16_000 / buffer.format.sampleRate) + 64
    guard let converter, let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: room) else { return }
    var given = false
    converter.convert(to: out, error: nil) { _, status in
      status.pointee = given ? .noDataNow : .haveData
      given = true
      return buffer
    }
    guard out.frameLength > 0, let p = out.floatChannelData?[0] else { return }
    let new = Array(UnsafeBufferPointer(start: p, count: Int(out.frameLength)))
    state.withLock { s in
      s.samples.append(contentsOf: new)
      s.total += new.count
      if s.samples.count > keep + 16_000 { s.samples.removeFirst(s.samples.count - keep) }
    }
  }

  /// The sound from place [from] until now.
  func since(_ from: Int) -> [Float] {
    state.withLock { s in
      let start = s.samples.count - (s.total - from)
      return Array(s.samples[max(0, start)...])
    }
  }
}

/// Half a minute of the person reading, to learn their voice from: through
/// the same filtered microphone Hands listens with, so it sounds the same.
final class VoiceRecorder {
  static let shared = VoiceRecorder()
  private var engine: AVAudioEngine?
  private let sound = HeardSound()

  /// Nil once it is recording; else why it cannot.
  func start() -> String? {
    guard AVCaptureDevice.authorizationStatus(for: .audio) != .denied else {
      return "Helmy may not use the microphone. Allow it in System Settings, Privacy & Security, Microphone."
    }
    Dictation.shared.stop()
    if let why = open(filtering: true) { return why }
    // As in Dictation: Bluetooth earbuds start with the filter and send no
    // sound (2026-12-17). Then it records without the filter.
    let filteredOne = engine
    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
      guard let self, let e = self.engine, e === filteredOne, !self.arrived.withLock({ $0 }) else { return }
      e.stop()
      e.inputNode.removeTap(onBus: 0)
      self.engine = nil
      _ = self.open(filtering: false)
    }
    return nil
  }

  /// Whether the microphone opened last has sent any sound yet.
  private let arrived = Locked(false)

  private func open(filtering: Bool) -> String? {
    let e = AVAudioEngine()
    let input = e.inputNode
    if filtering {
      try? input.setVoiceProcessingEnabled(true)
      input.isVoiceProcessingAGCEnabled = false
    }
    let format = input.outputFormat(forBus: 0)
    guard format.channelCount > 0 else { return "There is no microphone." }
    sound.clear()
    let sound = self.sound, arrived = self.arrived
    arrived.withLock { $0 = false }
    input.installTap(onBus: 0, bufferSize: 1024, format: format) { b, _ in
      arrived.withLock { $0 = true }
      sound.append(VoiceRecorder.first(b) ?? b)
    }
    e.prepare()
    do { try e.start() } catch {
      input.removeTap(onBus: 0)
      return "The microphone could not be started: \(error.localizedDescription)"
    }
    engine = e
    return nil
  }

  /// Stops, and learns the voice: nil when it did, else why not.
  func stop(_ done: @escaping (String?) -> Void) {
    guard let e = engine else { return done("Nothing was recorded.") }
    e.stop()
    e.inputNode.removeTap(onBus: 0)
    engine = nil
    VoicePrint.shared.learn(sound.since(0), done)
  }

  private static func first(_ b: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
    guard b.format.channelCount > 2, let from = b.floatChannelData,
          let f = AVAudioFormat(standardFormatWithSampleRate: b.format.sampleRate, channels: 1),
          let one = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: b.frameLength), let to = one.floatChannelData
    else { return nil }
    one.frameLength = b.frameLength
    to[0].update(from: from[0], count: Int(b.frameLength))
    return one
  }
}

/// A value one thread at a time may touch: OSAllocatedUnfairLock needs
/// macOS 13, and Helmy runs from 12.
final class Locked<T>: @unchecked Sendable {
  private var value: T
  private let lock = NSLock()
  init(_ value: T) { self.value = value }
  @discardableResult
  func withLock<R>(_ f: (inout T) throws -> R) rethrows -> R {
    lock.lock()
    defer { lock.unlock() }
    return try f(&value)
  }
}
