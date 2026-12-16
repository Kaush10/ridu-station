import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct CodeEntrySheetTests {
    private static func check(_ entry: String, in inputs: PublicInputs) -> CodeEntryCheck {
        let codes = EventsBoard(inputs).codes.includingManualRetries(in: inputs)
        return CodeEntryCheck(entry, in: codes, inputs: inputs)
    }

    private static func message(_ entry: String, in inputs: PublicInputs) -> String {
        check(entry, in: inputs).message(EventsFormat(region: .america), now: inputs.now)
    }

    @Test(arguments: [
        ("", CodeEntryCheck.incomplete), ("  ab ", .incomplete), ("FINALITY 34", .unsupportedCharacters),
        ("FINALITY-34", .unsupportedCharacters), ("CÓDIGO34", .unsupportedCharacters),
        ("New code: FINALITY34", .unsupportedCharacters), (String(repeating: "A", count: 33), .tooLong),
    ])
    func textThatCannotBeACodeSaysWhy(entry: String, expected: CodeEntryCheck) async throws {
        let check = try await Self.check(entry, in: openScene(.events).inputs)
        #expect(check == expected)
        #expect(check.candidate == nil)
        #expect(check.needsAttention == (expected != .incomplete))
    }

    @Test func aPastedCodeLosesItsInvisibleMarksAndOuterSpaceOnly() async throws {
        #expect(CodeEntryCheck.cleaned("\u{FEFF} finality34\u{200B}\n") == "FINALITY34")
        #expect(CodeEntryCheck.cleaned("finality34 now") == "FINALITY34 NOW")
        let inputs = try await openScene(.events).inputs
        #expect(Self.check("\u{200B}finality34\n", in: inputs).candidate?.code == "FINALITY34")
    }

    @Test func aListedCodeShowsItsRewardsAndAnUnlistedOneClaimsNothing() async throws {
        let inputs = try await openScene(.events).inputs
        #expect(Self.message("finality34", in: inputs) == "200 Polychromes · ends Mon Dec 7")
        #expect(Self.message("mycode", in: inputs) == "HoYoLAB checks this code when you redeem.")
        #expect(!Self.check("mycode", in: inputs).needsAttention)
    }

    @Test func savedAndListedCodesSayWhenTheyWereSettled() async throws {
        let inputs = try await openScene(.events).inputs
        #expect(Self.message("STATION2DEC", in: inputs) == "Already redeemed for this Proxy on Dec 2.")
        #expect(Self.message("HOLLOWDAY", in: inputs) == "This code ended Nov 28.")
    }

    nonisolated struct Outcome: Sendable, CustomTestStringConvertible {
        let retcode: Int
        let message: String
        let canRetry: Bool

        var testDescription: String { "retcode \(retcode)" }
    }

    nonisolated static let outcomes = [
        Outcome(retcode: 0, message: "Already redeemed for this Proxy on Dec 4.", canRetry: false),
        Outcome(retcode: -2017, message: "HoYoLAB says this UID already used this code.", canRetry: false),
        Outcome(retcode: -2001, message: "HoYoLAB says this code has ended.", canRetry: false),
        Outcome(retcode: -2003, message: "HoYoLAB doesn't know this code. Check it for typos.", canRetry: false),
        Outcome(retcode: -2011, message: "HoYoLAB says this UID can't use this code.", canRetry: false),
        Outcome(retcode: -2016, message: "HoYoLAB asked for a moment. Try again in 0:05.", canRetry: false),
        Outcome(retcode: -100, message: "Your sign-in expired. Sign in to HoYoLAB again.", canRetry: false),
        Outcome(retcode: 10035, message: "HoYoLAB wanted a captcha last time. You can try again.", canRetry: true),
    ]

    @Test(arguments: outcomes)
    func enteringACodeAgainShowsItsLastAnswer(_ outcome: Outcome) async throws {
        let station = try await EventsRedeemTests.station { _ in EventsRedeemTests.retcode(outcome.retcode) }
        try await station.redeem(#require(CodeRedemption.Code(rawValue: "MYCODE")))

        let check = Self.check("mycode", in: station.inputs)
        #expect(Self.message("mycode", in: station.inputs) == outcome.message)
        #expect((check.candidate != nil) == outcome.canRetry)
        #expect(check.needsAttention)
    }

    @Test func anEarlyEndNeverShowsAListedDateThatHasNotPassed() async throws {
        let station = try await EventsRedeemTests.station { _ in EventsRedeemTests.retcode(-2001) }
        try await station.redeem(#require(CodeRedemption.Code(rawValue: "FINALITY34")))
        #expect(Self.message("FINALITY34", in: station.inputs) == "HoYoLAB says this code has ended.")
    }

    @Test func anAccountThatCannotRedeemSaysWhatToDo() async throws {
        let guest = try await openScene(.todayColdStart).inputs
        #expect(Self.check("MYCODE", in: guest) == .signedOut)
        var readOnly = try await openScene(.events).inputs
        readOnly.canRedeemCodes = false
        #expect(Self.check("MYCODE", in: readOnly) == .signInCannotRedeem)
    }

    @Test func oneProxysAnswerNeverBlocksAnother() async throws {
        let station = try await EventsRedeemTests.station { _ in EventsRedeemTests.retcode(-2017) }
        let other = try await EventsRedeemTests.addSecondProfile(to: station)
        try await station.redeem(#require(CodeRedemption.Code(rawValue: "MYCODE")))
        #expect(Self.check("MYCODE", in: station.inputs) == .alreadyUsed)

        await station.selectProfile(other)
        #expect(Self.check("MYCODE", in: station.inputs).candidate?.code == "MYCODE")
    }
}
