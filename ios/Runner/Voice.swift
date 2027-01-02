import AVFoundation

/// Says when to get off, in Spanish and over the music, which goes down.
final class Voice: NSObject, AVSpeechSynthesizerDelegate {
  private lazy var engine: AVSpeechSynthesizer = {
    let engine = AVSpeechSynthesizer()
    engine.delegate = self
    return engine
  }()

  /// The Spanish of America; any other when the phone lacks it.
  private let spanish = ["es-MX", "es-US", "es-ES"].lazy
    .compactMap(AVSpeechSynthesisVoice.init(language:)).first

  /// Whether the phone has a voice in Spanish.
  func say(_ text: String) -> Bool {
    guard let spanish else { return false }
    let audio = AVAudioSession.sharedInstance()
    // No app can read the silent switch. The sound of "playback" passes over it,
    // and that of "ambient" does not: only the ears of the owner get the first.
    let inTheEars = audio.currentRoute.outputs.contains { Self.headphones.contains($0.portType) }
    do {
      try audio.setCategory(
        inTheEars ? .playback : .ambient,
        mode: inTheEars ? .voicePrompt : .default,
        options: .duckOthers)
      try audio.setActive(true)
    } catch {
      // In a call, for one. The notification says the same.
      return true
    }
    let words = AVSpeechUtterance(string: text)
    words.voice = spanish
    // The sound of the notification comes first.
    words.preUtteranceDelay = 0.9
    engine.speak(words)
    return true
  }

  func speechSynthesizer(_ engine: AVSpeechSynthesizer, didFinish _: AVSpeechUtterance) {
    guard !engine.isSpeaking else { return }
    // The music back to where it was.
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }

  private static let headphones: Set<AVAudioSession.Port> = [
    .headphones, .bluetoothA2DP, .bluetoothLE, .bluetoothHFP, .usbAudio,
  ]
}
