import Foundation
import Testing
@testable import LegatoAudio

@Suite struct TapWatchdogTests {
    /// Feeds 1 buffer per second; returns the actions that were not `.none`, with their time.
    private func run(_ dog: inout TapWatchdog, seconds: Int, from start: Int = 0, allZero: Bool, outputting: Bool) -> [(Int, TapWatchdog.Action)] {
        var out: [(Int, TapWatchdog.Action)] = []
        for t in start..<(start + seconds) {
            let a = dog.observe(allZero: allZero, otherProcessOutputting: outputting, at: TimeInterval(t))
            if a != .none { out.append((t, a)) }
        }
        return out
    }

    @Test func rapidRetryNeedsFlowingAudioAndActualZeroBuffers() {
        var dog = TapWatchdog()
        func buffer(_ time: Double, zero: Bool) -> TapWatchdog.Action {
            dog.observe(allZero: zero, otherProcessOutputting: true, at: time)
        }
        #expect(buffer(0, zero: false) == .none)
        #expect(buffer(1, zero: false) == .none)
        #expect(dog.poll(otherProcessOutputting: true, at: 2) == .none)
        #expect(buffer(2.5, zero: true) == .none)
        #expect(dog.poll(otherProcessOutputting: true, at: 2.75) == .none)
        #expect(buffer(2.75, zero: true) == .rebuild)
        dog.resetWindow()
        #expect(buffer(3, zero: true) == .none)
        #expect(buffer(3.25, zero: true) == .none)
        #expect(buffer(23, zero: true) == .reportSilent)
        #expect(buffer(24, zero: false) == .none)
        #expect(buffer(24.1, zero: true) == .none)
        #expect(buffer(24.5, zero: true) == .none)
    }

    @Test func idleOrSignalCancelsPendingRapidRetry() {
        for active in [true, false] {
            var dog = TapWatchdog()
            _ = dog.observe(allZero: false, otherProcessOutputting: true, at: 0)
            _ = dog.observe(allZero: false, otherProcessOutputting: true, at: 1)
            _ = dog.observe(allZero: true, otherProcessOutputting: true, at: 2)
            #expect(dog.observe(allZero: true, otherProcessOutputting: true, at: 2.25) == .rebuild)
            if active {
                _ = dog.observe(allZero: false, otherProcessOutputting: true, at: 2.26)
            } else {
                _ = dog.poll(otherProcessOutputting: false, at: 2.26)
            }
            #expect(!dog.rebuildRequested)
        }
    }

    @Test func zerosWhileOthersPlayRebuildThenReportSilent() {
        var dog = TapWatchdog(threshold: 20)
        let first = run(&dog, seconds: 21, allZero: true, outputting: true)
        #expect(first.map(\.1) == [.rebuild])
        #expect(first.first?.0 == 20)
        let second = run(&dog, seconds: 41, from: 21, allZero: true, outputting: true)
        #expect(second.map(\.1) == [.reportSilent])
    }

    @Test func zerosWhileNothingPlaysNeverTrigger() {
        var dog = TapWatchdog(threshold: 20)
        #expect(run(&dog, seconds: 600, allZero: true, outputting: false).isEmpty)
    }

    @Test func belowThresholdDoesNothing() {
        var dog = TapWatchdog(threshold: 20)
        #expect(run(&dog, seconds: 20, allZero: true, outputting: true).isEmpty)
    }

    @Test func realAudioResetsTheClock() {
        var dog = TapWatchdog(threshold: 20)
        #expect(run(&dog, seconds: 19, allZero: true, outputting: true).isEmpty)
        #expect(run(&dog, seconds: 1, from: 19, allZero: false, outputting: true).isEmpty)
        #expect(run(&dog, seconds: 19, from: 20, allZero: true, outputting: true).isEmpty)
    }

    @Test func recoveryAfterRebuildAllowsAnotherRebuildLater() {
        var dog = TapWatchdog(threshold: 20)
        #expect(run(&dog, seconds: 21, allZero: true, outputting: true).map(\.1) == [.rebuild])
        #expect(run(&dog, seconds: 5, from: 21, allZero: false, outputting: true).isEmpty)
        #expect(run(&dog, seconds: 21, from: 26, allZero: true, outputting: true).map(\.1) == [.rebuild])
    }
}
