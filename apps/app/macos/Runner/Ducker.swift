import AudioToolbox
import CoreAudio
import Foundation

/// Turns the computer's sound down while the person speaks to Hands, so it
/// hears them over a song or a video, the way Siri does; and back up after.
/// By the output's volume, which works whatever the microphone is: the filter
/// that can lower other sound is off with some earbuds (2026-12-17).
final class Ducker {
  static let shared = Ducker()

  /// How loud other sound stays while the person speaks, of what it was.
  static let level: Float32 = 0.15
  /// A pause between words is not the end of speaking.
  static let after: TimeInterval = 1.0

  private var was: (device: AudioObjectID, volume: Float32, set: Float32)?
  private var restore: Timer?

  /// Down while [on]; up again a moment after it is not.
  func duck(_ on: Bool) {
    restore?.invalidate()
    restore = nil
    if !on {
      guard was != nil else { return }
      restore = Timer.scheduledTimer(withTimeInterval: Ducker.after, repeats: false) { [weak self] _ in
        self?.up()
      }
      return
    }
    guard was == nil, let device = Ducker.output(), let volume = Ducker.volume(device), volume > 0.02 else { return }
    let set = volume * Ducker.level
    guard Ducker.setVolume(device, set) else { return }
    was = (device, volume, set)
  }

  /// Back to how it was, at once (Hands stopped, or Helmy quits).
  func up() {
    restore?.invalidate()
    restore = nil
    guard let w = was else { return }
    was = nil
    // Changed by the person meanwhile, or another output now: theirs stays.
    guard Ducker.output() == w.device, let now = Ducker.volume(w.device), abs(now - w.set) < 0.02 else { return }
    _ = Ducker.setVolume(w.device, w.volume)
  }

  private static var volumeAddress = AudioObjectPropertyAddress(
    mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
    mScope: kAudioDevicePropertyScopeOutput,
    mElement: kAudioObjectPropertyElementMain)

  private static func output() -> AudioObjectID? {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDefaultOutputDevice,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var id = AudioObjectID(0)
    var size = UInt32(MemoryLayout<AudioObjectID>.size)
    let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
    return status == noErr && id != 0 ? id : nil
  }

  private static func volume(_ device: AudioObjectID) -> Float32? {
    guard AudioObjectHasProperty(device, &volumeAddress) else { return nil }
    var v = Float32(0)
    var size = UInt32(MemoryLayout<Float32>.size)
    return AudioObjectGetPropertyData(device, &volumeAddress, 0, nil, &size, &v) == noErr ? v : nil
  }

  private static func setVolume(_ device: AudioObjectID, _ v: Float32) -> Bool {
    var settable = DarwinBoolean(false)
    guard AudioObjectIsPropertySettable(device, &volumeAddress, &settable) == noErr, settable.boolValue else { return false }
    var v = v
    return AudioObjectSetPropertyData(device, &volumeAddress, 0, nil, UInt32(MemoryLayout<Float32>.size), &v) == noErr
  }
}
