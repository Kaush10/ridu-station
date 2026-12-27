import Foundation
@testable import StationCore
import Testing

struct WatchWireTests {
    @Test func applicationContextEnforcesSnapshotByteLimitWhileEncodeAllowsUpToMaxPayloadBytes() throws {
        let small = WatchSamples.snapshot()
        let context = try WatchWire.applicationContext(small)
        #expect(try WatchWire.snapshot(in: context) == small)

        var medium = WatchSamples.snapshot()
        medium.checkedInArt = Data(repeating: 0xAA, count: 4_500)
        let encodedMedium = try WatchWire.encode(medium)
        #expect(encodedMedium.count >= WatchWire.snapshotByteLimit)
        #expect(encodedMedium.count <= WatchWire.maxPayloadBytes)
        #expect(try WatchWire.decodeSnapshot(encodedMedium) == medium)
        #expect(throws: WatchPayloadError.tooLarge(bytes: encodedMedium.count)) {
            try WatchWire.applicationContext(medium)
        }

        var huge = WatchSamples.snapshot()
        huge.checkedInArt = Data(repeating: 0xBB, count: WatchWire.maxPayloadBytes)
        do {
            _ = try WatchWire.encode(huge)
            Issue.record("Expected WatchPayloadError.tooLarge from encode")
        } catch WatchPayloadError.tooLarge(let bytes) {
            #expect(bytes > WatchWire.maxPayloadBytes)
        }
        do {
            _ = try WatchWire.applicationContext(huge)
            Issue.record("Expected WatchPayloadError.tooLarge from applicationContext")
        } catch WatchPayloadError.tooLarge(let bytes) {
            #expect(bytes > WatchWire.maxPayloadBytes)
        }
    }

    @Test func decodeSnapshotEnforcesMaxPayloadBytesBeforeJSONDecoding() throws {
        let oversizedGarbage = Data(repeating: 0xFF, count: WatchWire.maxPayloadBytes + 1)
        #expect(throws: WatchPayloadError.tooLarge(bytes: oversizedGarbage.count)) {
            try WatchWire.decodeSnapshot(oversizedGarbage)
        }
        #expect(throws: WatchPayloadError.tooLarge(bytes: oversizedGarbage.count)) {
            try WatchWire.snapshot(in: [WatchWire.snapshotKey: oversizedGarbage])
        }

        let futureHeader = Data(#"{"schemaVersion":99}"#.utf8)
        let oversizedFuture = futureHeader + Data(repeating: 0x20, count: WatchWire.maxPayloadBytes + 1 - futureHeader.count)
        #expect(throws: WatchPayloadError.tooLarge(bytes: oversizedFuture.count)) {
            try WatchWire.decodeSnapshot(oversizedFuture)
        }

        let valid = WatchSamples.snapshot()
        let encoded = try WatchWire.encode(valid)
        let exactCeiling = encoded + Data(repeating: 0x20, count: WatchWire.maxPayloadBytes - encoded.count)
        #expect(try WatchWire.decodeSnapshot(exactCeiling) == valid)
        #expect(try WatchWire.snapshot(in: [WatchWire.snapshotKey: exactCeiling]) == valid)

        let overCeiling = exactCeiling + Data([0x20])
        #expect(throws: WatchPayloadError.tooLarge(bytes: overCeiling.count)) {
            try WatchWire.decodeSnapshot(overCeiling)
        }
    }

    @Test func decodeSnapshotChecksSchemaVersionHeaderBeforeFullDecoding() {
        let futurePayload = Data(#"{"schemaVersion":99,"futureOnlyField":[1,2,3]}"#.utf8)
        #expect(throws: WatchPayloadError.unsupportedVersion(99)) {
            try WatchWire.decodeSnapshot(futurePayload)
        }
        #expect(throws: WatchPayloadError.unsupportedVersion(99)) {
            try WatchWire.snapshot(in: [WatchWire.snapshotKey: futurePayload])
        }

        let olderPayload = Data(#"{"schemaVersion":0}"#.utf8)
        #expect(throws: WatchPayloadError.unsupportedVersion(0)) {
            try WatchWire.decodeSnapshot(olderPayload)
        }

        let brokenCurrent = Data(#"{"schemaVersion":1,"region":123}"#.utf8)
        #expect(throws: WatchPayloadError.malformed) { try WatchWire.decodeSnapshot(brokenCurrent) }
        #expect(throws: WatchPayloadError.malformed) { try WatchWire.decodeSnapshot(Data()) }
        #expect(throws: WatchPayloadError.malformed) { try WatchWire.decodeSnapshot(Data("{".utf8)) }
        #expect(throws: WatchPayloadError.missing) { try WatchWire.snapshot(in: [:]) }
        #expect(throws: WatchPayloadError.missing) { try WatchWire.snapshot(in: [WatchWire.snapshotKey: "not data"]) }
    }

    @Test func snapshotAndClaimReplyRejectUnorderedOrExcessTimers() throws {
        let deadlines = (1...6).map { index in
            WatchStationSnapshot.Deadline(kind: .event, title: "Event \(index)",
                                          closesAt: WatchSamples.after(minutes: Double(index)))
        }
        let data = try WatchWire.encode(WatchSamples.snapshot())
        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        for timers in [[deadlines[1], deadlines[0]], deadlines] {
            json["timers"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(timers))
            let snapshot = try JSONSerialization.data(withJSONObject: json)
            let reply = try JSONSerialization.data(withJSONObject: ["claimed": ["_0": json]])
            #expect(throws: WatchPayloadError.malformed) { try WatchWire.decodeSnapshot(snapshot) }
            #expect(throws: WatchPayloadError.malformed) {
                try WatchWire.result(in: [WatchWire.resultKey: reply])
            }
        }
    }

    @Test func resultInReplyChecksNestedSchemaVersionHeaderBeforeFullDecoding() {
        let futureClaimed = Data(#"{"claimed":{"_0":{"schemaVersion":99,"brandNewRequiredField":[1,2,3]}}}"#.utf8)
        #expect(throws: WatchPayloadError.unsupportedVersion(99)) {
            try WatchWire.result(in: [WatchWire.resultKey: futureClaimed])
        }

        let futureAlreadyClaimed = Data(#"{"alreadyClaimed":{"_0":{"schemaVersion":42,"renamedRegion":7}}}"#.utf8)
        #expect(throws: WatchPayloadError.unsupportedVersion(42)) {
            try WatchWire.result(in: [WatchWire.resultKey: futureAlreadyClaimed])
        }

        let olderClaimed = Data(#"{"claimed":{"_0":{"schemaVersion":0}}}"#.utf8)
        #expect(throws: WatchPayloadError.unsupportedVersion(0)) {
            try WatchWire.result(in: [WatchWire.resultKey: olderClaimed])
        }

        let brokenCurrentClaimed = Data(#"{"claimed":{"_0":{"schemaVersion":1}}}"#.utf8)
        #expect(throws: WatchPayloadError.malformed) {
            try WatchWire.result(in: [WatchWire.resultKey: brokenCurrentClaimed])
        }

        let missingVersion = Data(#"{"claimed":{"_0":{"proxyName":"Proxy"}}}"#.utf8)
        #expect(throws: WatchPayloadError.malformed) {
            try WatchWire.result(in: [WatchWire.resultKey: missingVersion])
        }

        let unknownCase = Data(#"{"futureResult":{}}"#.utf8)
        #expect(throws: WatchPayloadError.malformed) {
            try WatchWire.result(in: [WatchWire.resultKey: unknownCase])
        }

        #expect(throws: WatchPayloadError.malformed) {
            try WatchWire.result(in: [WatchWire.resultKey: Data("{".utf8)])
        }
        #expect(throws: WatchPayloadError.missing) { try WatchWire.result(in: [:]) }
        #expect(throws: WatchPayloadError.missing) { try WatchWire.result(in: [WatchWire.resultKey: 42]) }
    }

    @Test func resultInReplyEnforcesMaxPayloadBytesBeforeJSONDecoding() throws {
        let oversizedGarbage = Data(repeating: 0xFF, count: WatchWire.maxPayloadBytes + 1)
        #expect(throws: WatchPayloadError.tooLarge(bytes: oversizedGarbage.count)) {
            try WatchWire.result(in: [WatchWire.resultKey: oversizedGarbage])
        }

        let futureClaimed = Data(#"{"claimed":{"_0":{"schemaVersion":99}}}"#.utf8)
        let oversizedFuture = futureClaimed
            + Data(repeating: 0x20, count: WatchWire.maxPayloadBytes + 1 - futureClaimed.count)
        #expect(throws: WatchPayloadError.tooLarge(bytes: oversizedFuture.count)) {
            try WatchWire.result(in: [WatchWire.resultKey: oversizedFuture])
        }

        let validResult = WatchCommandResult.claimed(WatchSamples.snapshot())
        let encoded = try JSONEncoder().encode(validResult)
        let exactCeiling = encoded + Data(repeating: 0x20, count: WatchWire.maxPayloadBytes - encoded.count)
        #expect(try WatchWire.result(in: [WatchWire.resultKey: exactCeiling]) == validResult)

        let overCeiling = exactCeiling + Data([0x20])
        #expect(throws: WatchPayloadError.tooLarge(bytes: overCeiling.count)) {
            try WatchWire.result(in: [WatchWire.resultKey: overCeiling])
        }
    }

    @Test func replyEnforcesMaxPayloadBytesAndRoundTripsAllCommandResults() throws {
        let snapshot = WatchSamples.snapshot()
        let validResults: [WatchCommandResult] = [
            .claimed(snapshot),
            .alreadyClaimed(snapshot),
            .accountMismatch,
            .requiresPhone(reason: "Open on iPhone"),
            .failed(message: "Try again"),
        ]
        for expected in validResults {
            let reply = WatchWire.reply(expected)
            #expect(try WatchWire.result(in: reply) == expected)
        }

        var hugeSnapshot = WatchSamples.snapshot()
        hugeSnapshot.checkedInArt = Data(repeating: 0xCC, count: WatchWire.maxPayloadBytes)
        let droppedSnapshotReply = WatchWire.reply(.claimed(hugeSnapshot))
        #expect(droppedSnapshotReply.isEmpty)
        #expect(throws: WatchPayloadError.missing) { try WatchWire.result(in: droppedSnapshotReply) }

        let oversizedFailure = WatchCommandResult.failed(message: String(repeating: "x", count: WatchWire.maxPayloadBytes + 100))
        let droppedFailureReply = WatchWire.reply(oversizedFailure)
        #expect(droppedFailureReply.isEmpty)
        #expect(throws: WatchPayloadError.missing) { try WatchWire.result(in: droppedFailureReply) }
    }

    @Test func commandsRoundTripAndRejectInvalidPayloads() {
        let bound = WatchCommand.claimDailyCheckIn(uid: WatchSamples.uid)
        #expect(WatchWire.command(in: WatchWire.message(bound)) == bound)
        #expect(WatchWire.command(in: WatchWire.message(.legacyClaimDailyCheckIn)) == .legacyClaimDailyCheckIn)
        #expect(WatchWire.command(in: [:]) == nil)
        #expect(WatchWire.command(in: [WatchWire.commandKey: "claimDailyCheckInForUID"]) == nil)
        #expect(WatchWire.command(in: [WatchWire.commandKey: "claimDailyCheckInForUID", WatchWire.uidKey: ""]) == nil)
        #expect(WatchWire.command(in: [WatchWire.commandKey: "claimDailyCheckInForUID", WatchWire.uidKey: 123]) == nil)
        #expect(WatchWire.command(in: [WatchWire.commandKey: "unknown"]) == nil)
    }
}
