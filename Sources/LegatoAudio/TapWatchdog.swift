import Foundation

/// Decides when the system-audio tap has gone silently dead (a denied permission or a macOS fault
/// can deliver zeros, or callbacks can stop entirely). Pure: time and observations are injected.
///
/// An active output is only a hint: the other process can also be playing silence.
/// Request one rebuild per sustained absence of signal, then warn if the replacement stays silent.
/// Idle playback restarts the timer. Only actual signal clears a warning.
public struct TapWatchdog: Sendable {
    public enum Action: Sendable, Equatable {
        case none
        /// Tear the tap down and build it again.
        case rebuild
        /// A rebuild did not help: report `.systemAudioSilent`.
        case reportSilent
    }

    private let threshold: TimeInterval
    private var zeroSince: TimeInterval?
    private(set) var rebuildRequested = false
    private(set) var reported = false

    /// A successful build establishes a new observation window, not proof of signal.
    mutating func didRebuild() {
        zeroSince = nil
    }

    private mutating func playbackEnded() {
        zeroSince = nil
        rebuildRequested = false
    }

    public init(threshold: TimeInterval = 20) {
        self.threshold = threshold
    }

    public mutating func observe(allZero: Bool, otherProcessOutputting: Bool, at now: TimeInterval) -> Action {
        guard allZero, otherProcessOutputting else {
            playbackEnded()
            if !allZero { reported = false }
            return .none
        }
        let since = zeroSince ?? now
        zeroSince = since
        guard now - since >= threshold else { return .none }
        if !rebuildRequested {
            rebuildRequested = true
            zeroSince = now
            return .rebuild
        }
        guard !reported else { return .none }
        reported = true
        return .reportSilent
    }
}
