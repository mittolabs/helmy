import AVFoundation
import Speech
import os

/// Speech made into words by the recognizer that came with macOS 26, on this
/// Mac. Dictation (MainFlutterWindow.swift) gives it the microphone and keeps
/// the old one for what this cannot do: an older macOS, a language it lacks,
/// or its model not downloaded yet.
///
/// Measured 2026-12-15 on 731 spoken words: 1.5% wrong, where the old one had
/// 4.9%. It takes no list of names (one given changed nothing).
@available(macOS 26.0, *)
final class SpokenWords {
  /// What was said since the last [settle], each time it changes. On main.
  var changed: (String) -> Void = { _ in }
  var failed: (Error) -> Void = { _ in }

  private let analyzer: SpeechAnalyzer
  private let transcriber: SpeechTranscriber
  private let format: AVAudioFormat
  private let input: AsyncStream<AnalyzerInput>
  private let feed: AsyncStream<AnalyzerInput>.Continuation
  private var converter: AVAudioConverter?

  // On main. Words it will not change, and words it may.
  private var sure = "", loose = ""
  /// How far into the sound it is sure of, in seconds.
  private var sureTo = 0.0
  private var settling: ((String) -> Void)?
  /// A sentence was handed over before it was sure of it: its last word on
  /// that sentence is still to come, and is not the next one's.
  private var stale = false
  /// When it was last given silence, for the pause going on now.
  private var hurried: Date?

  /// Gets each sentence as it ends, when set: at about half a second of real
  /// silence after one that sounds whole, longer after one that does not.
  var ended: ((String) -> Void)? {
    didSet {
      watch?.invalidate()
      guard ended != nil else { return }
      watch = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in self?.look() }
    }
  }
  private var watch: Timer?
  /// A voice began after a pause (true), or it was only a noise (false).
  var speaking: (Bool) -> Void = { _ in }
  private var talking = false

  /// The microphone's side: how much sound there was, where the last voice in
  /// it was, and how long it has been quiet.
  private struct Level { var at = 0.0, voice = 0.0, quiet = 0.0, floor = -50.0, least = -52.0 }
  private let level = OSAllocatedUnfairLock(initialState: Level())

  /// The filter that takes out the Mac's own sound leaves the room quieter,
  /// and voices with it.
  var filtered = false { didSet { level.withLock { [filtered] in $0.least = filtered ? -60 : -52 } } }

  private var results: Task<Void, Never>?

  /// The language to listen in, when this can hear it now. Its model is
  /// fetched when it is missing, for the next time.
  static func ready() async -> Locale? {
    guard SpeechTranscriber.isAvailable else { return nil }
    var found = await SpeechTranscriber.supportedLocale(equivalentTo: .current)
    if found == nil {
      // English from a country it does not list is still English.
      let same = await SpeechTranscriber.supportedLocales.filter {
        $0.language.languageCode == Locale.current.language.languageCode
      }
      found = same.first { $0.region == .unitedStates } ?? same.first
    }
    guard let locale = found else { return nil }
    let module = SpokenWords.module(locale)
    if await AssetInventory.status(forModules: [module]) == .installed { return locale }
    // On this Mac already, it is ready at once; else it is fetched meanwhile.
    let fetch = Task.detached {
      try? await AssetInventory.assetInstallationRequest(supporting: [module])?.downloadAndInstall()
    }
    for _ in 0..<15 {
      try? await Task.sleep(for: .milliseconds(100))
      if await AssetInventory.status(forModules: [module]) == .installed { return locale }
    }
    _ = fetch
    return nil
  }

  private static func module(_ locale: Locale) -> SpeechTranscriber {
    SpeechTranscriber(
      locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults],
      attributeOptions: [])
  }

  init?(_ locale: Locale) async {
    transcriber = SpokenWords.module(locale)
    guard let f = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else { return nil }
    format = f
    analyzer = SpeechAnalyzer(
      modules: [transcriber], options: .init(priority: .userInitiated, modelRetention: .lingering))
    (input, feed) = AsyncStream.makeStream(of: AnalyzerInput.self)
    do {
      try await analyzer.prepareToAnalyze(in: f)
      try await analyzer.start(inputSequence: input)
    } catch { return nil }
    results = Task { [weak self, transcriber] in
      do {
        for try await r in transcriber.results {
          await MainActor.run { [weak self] in self?.took(r) }
        }
      } catch {
        await MainActor.run { [weak self] in self?.failed(error) }
      }
    }
  }

  /// Sound from the microphone, in its own format. From one thread.
  func append(_ buffer: AVAudioPCMBuffer) {
    measure(buffer)
    if converter?.inputFormat != buffer.format {
      converter = AVAudioConverter(from: buffer.format, to: format)
      converter?.primeMethod = .none
    }
    let room = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate) + 64
    guard let converter, let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: room) else { return }
    var given = false
    converter.convert(to: out, error: nil) { _, status in
      status.pointee = given ? .noDataNow : .haveData
      given = true
      return buffer
    }
    guard out.frameLength > 0 else { return }
    feed.yield(AnalyzerInput(buffer: out))
  }

  /// A voice stands out over the room: the quietest it has been lately.
  private func measure(_ b: AVAudioPCMBuffer) {
    guard let x = b.floatChannelData?[0], b.frameLength > 0 else { return }
    var sum: Float = 0
    for i in 0..<Int(b.frameLength) { sum += x[i] * x[i] }
    let db = Double(max(-80, 10 * log10(sum / Float(b.frameLength) + 1e-9)))
    let took = Double(b.frameLength) / b.format.sampleRate
    level.withLock { l in
      l.at += took
      l.floor = min(-35, db < l.floor ? db : l.floor + took * 0.5)
      if db > max(l.floor + 12, l.least) { (l.voice, l.quiet) = (l.at, 0) } else { l.quiet += took }
    }
  }

  /// It hears in pieces of about a second, and is sure of its words only once
  /// a piece of silence has gone by. Given that silence at once, it is sure in
  /// a moment, and the person need not wait for a real one.
  private func hurry() {
    let seconds = 2.0
    guard let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(format.sampleRate * seconds))
    else { return }
    // New buffers hold zeros.
    b.frameLength = b.frameCapacity
    level.withLock { $0.at += seconds }
    feed.yield(AnalyzerInput(buffer: b))
  }

  private var said: String { (sure + loose).trimmingCharacters(in: .whitespacesAndNewlines) }

  private func took(_ r: SpeechTranscriber.Result) {
    if r.isFinal { sureTo = max(sureTo, r.range.end.seconds) }
    if stale {
      if r.isFinal { stale = false }
      return
    }
    let text = String(r.text.characters)
    if r.isFinal { sure += text; loose = "" } else { loose = text }
    changed(said)
    if loose.isEmpty, settling != nil { done() }
  }

  /// Whether the sentence being said is over.
  private func look() {
    guard settling == nil else { return }
    let l = level.withLock { $0 }
    if !talking, l.voice > 0, l.quiet < 0.05 {
      talking = true
      speaking(true)
    } else if talking, l.quiet > 1.6, said.isEmpty {
      talking = false
      speaking(false)
    }
    guard l.voice > 0, l.quiet >= 0.35 else { return hurried = nil }
    guard let since = hurried else {
      // Nothing new was said since the last time.
      if sureTo >= l.voice, loose.isEmpty { return }
      hurried = Date()
      return hurry()
    }
    let text = said
    guard !text.isEmpty else { return }
    let known = loose.isEmpty && sureTo >= l.voice - 0.2
    guard known || Date().timeIntervalSince(since) > 1 else { return }
    guard l.quiet >= (SpokenWords.soundsWhole(text) ? 0.5 : 1.6) else { return }
    hand(text)
  }

  private func hand(_ text: String) {
    stale = !loose.isEmpty
    (sure, loose) = ("", "")
    talking = false
    ended?(text)
  }

  private static let hanging: Set<String> = [
    "a", "an", "the", "my", "your", "his", "her", "its", "our", "their", "this", "that", "these", "those", "some", "any", //
    "to", "of", "in", "on", "at", "for", "from", "with", "by", "into", "onto", "about", "as", "than", "between", "under",
    "and", "or", "but", "then", "so", "because", "if", "when", "while", "which", "who", "where", "what", "how",
    "uh", "um", "er", "hmm", "like", "okay", "ok", "also", "please", "just", "is", "are", "was", "be", "can", "could",
    "would", "will", "i", "you", "we", "they", "want", "need", "let", "lets", "open", "set", "make", "add", "send",
    "type", "click", "press", "find", "search", "create", "write", "put", "move", "tell", "schedule", "invite",
    "include", "change", "replace", "rename", "go", "show", "give", "am", "pm",
  ]
  // "Send" and "open" alone are orders; "8 AM" ends one as often as not.
  private static let wholeAlone: Set<String> = ["open", "send", "search", "show", "click", "press", "okay", "ok", "this", "that"]

  /// Whether words could be all of what someone had to say: English only, and
  /// in other languages everything could.
  static func soundsWhole(_ text: String) -> Bool {
    let words = text.lowercased().split { !($0.isLetter || $0.isNumber || $0 == "'") }.map(String.init)
    guard let last = words.last else { return false }
    if words.count == 1 { return wholeAlone.contains(last) || !hanging.contains(last) }
    if ["am", "pm", "this", "that", "okay", "ok", "please", "so", "like"].contains(last) { return true }
    return !hanging.contains(last)
  }

  /// The person paused: [then] gets what was said, once it is sure of it or
  /// 0.4 s from now. What is said next starts anew.
  func settle(_ then: @escaping (String) -> Void) {
    guard settling == nil else { return }
    settling = then
    if loose.isEmpty { return done() }
    Task { [analyzer] in try? await analyzer.finalize(through: nil) }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.done() }
  }

  private func done() {
    guard let then = settling else { return }
    let text = said
    settling = nil
    stale = !loose.isEmpty
    (sure, loose) = ("", "")
    then(text)
  }

  func stop() {
    ended = nil
    speaking = { _ in }
    settling = nil
    changed = { _ in }
    failed = { _ in }
    feed.finish()
    results?.cancel()
    Task { [analyzer] in await analyzer.cancelAndFinishNow() }
  }
}
