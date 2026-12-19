import Foundation

/// Runs on 20 ms mono frames at 16 kHz. No microphone data leaves the audio window.
struct TurnGate {
  static let quietMS = 780
  private var voicedFrames = 0
  static let speechQuietMS = 768
  // Silero produces one probability for each 32 ms of 16 kHz input.
  mutating func speech(_ probability: Float, interrupting: Bool) -> Bool {
    guard !ended else { return false }
    if !started {
      run = probability >= (interrupting ? 0.75 : 0.5) ? run + 1 : 0
      started = run >= (interrupting ? 6 : 3)
    } else {
      voicedFrames += 1
      quiet = probability < 0.32 ? quiet + 1 : 0
      timedOut = voicedFrames >= 782
      ended = quiet >= Self.speechQuietMS / 32 || timedOut
    }
    return ended
  }
  private var floor = 0.002
  private var levels = [Double]()
  private var run = 0, quiet = 0, frames = 0
  private var peak = 0.0
  private(set) var started = false
  private(set) var ended = false
  private(set) var timedOut = false
  mutating func accept(_ rms: Double) -> Bool {
    guard !ended else { return false }
    if started { voicedFrames += 1 }
    frames += 1
    levels.append(rms)
    if levels.count > 100 { levels.removeFirst() }
    if frames.isMultiple(of: 5) {
      let low = levels.sorted()[levels.count / 10]
      if !started { floor = max(0.0006,low) }
      else { floor = max(0.0006,min(low,peak * 0.32)) }
    }
    peak = max(rms,peak * 0.995)
    let threshold = started ? max(0.002, floor * 1.65, peak * 0.07) : max(0.003, floor * 2.15)
    if !started {
      // Keep the opening syllable even if the person starts before calibration.
      if rms > threshold || (frames <= 10 && rms > 0.014) { run += 1 }
      else { run = max(0,run-2) }
      if run >= 5 { started = true }
    } else {
      quiet = rms > threshold ? 0 : quiet + 1
    }
    timedOut = voicedFrames >= 1250
    ended = (started && quiet >= Self.quietMS/20) || timedOut
    return ended
  }
}
