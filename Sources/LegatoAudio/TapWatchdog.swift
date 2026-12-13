import Foundation

/// Decides when the system-audio tap has gone silently dead (a denied permission or a macOS fault
/// can deliver zeros, or callbacks can stop entirely). Pure: time and observations are injected.
///
/// An active output is only a hint: the other process can also be playing silence.
/// Try rapid recovery once per dropout. After warning, keep retrying at the normal interval.
/// Idle playback restarts the timer. Only actual signal clears a warning.
public struct TapWatchdog: Sendable {
    public enum Action: Sendable, Equatable {
        case none
        /// Tear the tap down and build it again.
        case rebuild
        /// A rebuild did not help: report `.systemAudioSilent`.
        case reportSilent
    }

    static let playbackPollSeconds: TimeInterval = 1
    // A guest capture recovered after restarting at 250 ms of exact zeros mid-playback.
    private static let dropoutSeconds: TimeInterval = 0.25
    private let threshold: TimeInterval
    private var quietSince: TimeInterval?
    private var zeroBufferSince: TimeInterval?
    private var flowSince: TimeInterval?
    private var rapidRetryArmed = false
    private(set) var rebuildRequested = false
    private(set) var reported = false

    /// A successful build establishes a new observation window, not proof of signal.
    mutating func resetWindow() {
        if reported { rebuildRequested = false }
        quietSince = nil
        zeroBufferSince = nil
        flowSince = nil
        rapidRetryArmed = false
    }

    /// Once the caller has displayed the warning, allow another slow repair without
    /// dismissing it. Until then a queued warning must not cause another rebuild.
    mutating func warningDelivered(at now: TimeInterval) {
        resetWindow()
        quietSince = now
    }

    public init(threshold: TimeInterval = 20) {
        self.threshold = threshold
    }

    /// A poll can detect missing callbacks, but cannot prove the tap supplied exact zeros.
    mutating func poll(otherProcessOutputting: Bool, at now: TimeInterval) -> Action {
        guard otherProcessOutputting else {
            resetWindow()
            rebuildRequested = false
            return .none
        }
        return checkSilence(at: now, rapidRetry: false)
    }

    public mutating func observe(allZero: Bool, otherProcessOutputting: Bool, at now: TimeInterval) -> Action {
        if !allZero { reported = false }
        guard otherProcessOutputting else { return poll(otherProcessOutputting: false, at: now) }
        if !allZero {
            // Require a fresh interval of healthy playback after each repair. A single
            // blip cannot arm another rapid retry, and brief zero crossings are harmless.
            if let start = zeroBufferSince, now - start >= Self.dropoutSeconds { flowSince = nil }
            let start = flowSince ?? now
            flowSince = start
            rapidRetryArmed = now - start >= Self.playbackPollSeconds
            zeroBufferSince = nil
            quietSince = nil
            rebuildRequested = false
            return .none
        }
        let start = zeroBufferSince ?? now
        zeroBufferSince = start
        return checkSilence(at: now, rapidRetry: rapidRetryArmed && now - start >= Self.dropoutSeconds)
    }

    private mutating func checkSilence(at now: TimeInterval, rapidRetry: Bool) -> Action {
        let since = quietSince ?? now
        quietSince = since
        if !rebuildRequested && (rapidRetry || now - since >= threshold) {
            rebuildRequested = true
            quietSince = now
            return .rebuild
        }
        guard rebuildRequested, !reported, now - since >= threshold else { return .none }
        reported = true
        return .reportSilent
    }
}
