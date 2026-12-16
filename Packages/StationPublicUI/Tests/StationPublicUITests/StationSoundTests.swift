import AVFAudio
import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct StationSoundTests {
    @Test(arguments: StationSound.allCases)
    func bundledCueDecodes(_ cue: StationSound) throws {
        let url = try #require(cue.url(in: .module))
        let player = try AVAudioPlayer(contentsOf: url)
        #expect(player.numberOfChannels == 1)
        #expect((0.05...1.0).contains(player.duration))
    }

    @Test func localPreferenceDefaultsOnAndRemembersOptOut() throws {
        let suite = "StationSoundTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(StationSound.isEnabled(in: defaults))
        defaults.set(false, forKey: StationSound.enabledKey)
        let reopened = try #require(UserDefaults(suiteName: suite))
        #expect(!StationSound.isEnabled(in: reopened))
        defaults.set(true, forKey: StationSound.enabledKey)
        #expect(StationSound.isEnabled(in: defaults))
    }

    @Test func checkInOnlyConfirmsANewClaim() async throws {
        let station = try await openScene(.todayCheckIn)
        var sounds: [StationSound] = []
        let claim = await station.performCheckIn { sounds.append($0) }
        let repeatClaim = await station.performCheckIn { sounds.append($0) }
        #expect(claim == .signed)
        #expect(repeatClaim == .alreadySigned)
        #expect(sounds == [.receipt])
    }

    @Test func onlyFreshRedemptionAnswersProduceFeedback() async throws {
        let station = try await EventsRedeemTests.station { _ in EventsRedeemTests.retcode(0) }
        let code = try #require(CodeRedemption.Code(rawValue: "FINALITY34"))
        var first = RedemptionFeedback()
        first.record(await station.performRedemption(code))
        #expect(first.sound == .receipt)
        var duplicate = RedemptionFeedback()
        duplicate.record(await station.performRedemption(code))
        #expect(duplicate.sound == nil)
    }

    @Test func batchGivesOneReceiptEvenWithSkippedOrFailedCodes() {
        var batch = RedemptionFeedback()
        batch.record(.alreadyRedeemed)
        batch.record(.expired)
        batch.record(.failed(.cancelled))
        batch.record(.rateLimited(until: .distantFuture))
        #expect(batch.sound == nil)
        batch.record(.sessionExpired)
        #expect(batch.sound == .softError)
        batch.record(.redeemed)
        batch.record(.redeemed)
        batch.record(.captchaRequired)
        #expect(batch.sound == .receipt)
    }
}
