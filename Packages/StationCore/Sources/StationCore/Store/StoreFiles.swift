import Foundation

enum StoreFiles {
    static func encoder(dates: JSONEncoder.DateEncodingStrategy = .custom(encodeGameDate)) -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = dates
        return encoder
    }

    static func decoder(dates: JSONDecoder.DateDecodingStrategy = .custom(decodeGameDate)) -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = dates
        return decoder
    }

    private static func encodeGameDate(_ date: Date, to encoder: Encoder) throws {
        guard GameClock.supportedInstants.contains(date) else {
            throw EncodingError.invalidValue(date, .init(codingPath: encoder.codingPath, debugDescription: "Date outside game calendar"))
        }
        try date.encode(to: encoder)
    }

    private static func decodeGameDate(from decoder: Decoder) throws -> Date {
        let date = try Date(from: decoder)
        guard GameClock.supportedInstants.contains(date) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Date outside game calendar"))
        }
        return date
    }

    static let maxQuarantineBackups = 2
    static let maxQuarantineCollision = 10_000

    static func write(_ data: Data, to url: URL, excludeFromBackup: Bool = false) throws(StoreFileError) {
        if !excludeFromBackup {
            do {
                try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                return
            } catch {
                StationLog.record(.store(.fileWriteFailed))
                throw StoreFileError(url, error)
            }
        }
        let staging = url.deletingLastPathComponent().appending(path: ".write-\(UUID().uuidString).tmp")
        var moved = false
        defer {
            if !moved { try? remove(staging) }
        }
        do {
            try data.write(to: staging, options: [.completeFileProtectionUntilFirstUserAuthentication])
            var stagingURL = staging
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try stagingURL.setResourceValues(values)
            guard Darwin.rename(staging.path, url.path) == 0 else {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
            }
            moved = true
        } catch {
            StationLog.record(.store(.fileWriteFailed))
            throw StoreFileError(url, error)
        }
    }

    static func setExcludedFromBackup(_ excluded: Bool, at url: URL) {
        var target = url
        target.removeAllCachedResourceValues()
        if (try? target.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup) == excluded {
            return
        }
        var values = URLResourceValues()
        values.isExcludedFromBackup = excluded
        try? target.setResourceValues(values)
    }

    static func read(_ url: URL) throws(StoreFileError) -> Data? {
        do {
            return try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        } catch {
            StationLog.record(.store(.fileReadFailed))
            throw StoreFileError(url, error)
        }
    }

    static func createFolder(_ url: URL) throws(StoreFileError) {
        do {
            #if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
            let attributes: [FileAttributeKey: Any]? = [
                .protectionKey: FileProtectionType.completeUntilFirstUserAuthentication,
            ]
            #else
            let attributes: [FileAttributeKey: Any]? = nil
            #endif
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true,
                                                    attributes: attributes)
        } catch {
            throw StoreFileError(url, error)
        }
    }

    static func move(_ source: URL, to destination: URL) throws(StoreFileError) {
        do {
            try FileManager.default.moveItem(at: source, to: destination)
        } catch {
            throw StoreFileError(source, error)
        }
    }

    static func rename(_ source: URL, to destination: URL) throws(StoreFileError) {
        guard Darwin.rename(source.path, destination.path) == 0 else {
            throw StoreFileError(destination, NSError(domain: NSPOSIXErrorDomain, code: Int(errno)))
        }
    }

    static func renameIfAbsent(_ source: URL, to destination: URL) throws(StoreFileError) -> Bool {
        if Darwin.renamex_np(source.path, destination.path, UInt32(RENAME_EXCL)) == 0 { return true }
        let code = errno
        if code == EEXIST { return false }
        throw StoreFileError(destination, NSError(domain: NSPOSIXErrorDomain, code: Int(code)))
    }

    /// Puts lost bytes back without replacing a file another writer saved first. Returns what `url` now holds.
    static func restoreIfMissing(_ data: Data, to url: URL) throws(StoreFileError) -> Data {
        let staging = url.deletingLastPathComponent().appending(path: ".restore-\(UUID().uuidString).tmp")
        try write(data, to: staging)
        defer { try? remove(staging) }
        if try renameIfAbsent(staging, to: url) { return data }
        return try read(url) ?? data
    }

    static func contents(of folder: URL) throws(StoreFileError) -> [URL] {
        guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
        do {
            return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        } catch {
            throw StoreFileError(folder, error)
        }
    }

    static func remove(_ url: URL) throws(StoreFileError) {
        do {
            try FileManager.default.removeItem(at: url)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            return
        } catch {
            throw StoreFileError(url, error)
        }
    }

    /// Moves a corrupt store file to a timestamped `.corrupt` backup in the same folder, marks it excluded from device
    /// backup, and bounds the folder to at most `maxBackups` quarantined copies for that file stem.
    @discardableResult
    static func quarantineCorruptFile(_ url: URL, at now: Date,
                                      maxBackups: Int = maxQuarantineBackups) throws(StoreFileError) -> URL {
        let folder = url.deletingLastPathComponent()
        let ext = url.pathExtension
        let stem = url.deletingPathExtension().lastPathComponent
        let suffixExt = ext.isEmpty ? "" : ".\(ext)"
        let prefix = "\(stem).corrupt-"
        let stamp = clampedEpochSeconds(now)
        let existing = try contents(of: folder)
        let taken = Set(existing.map(\.lastPathComponent))
        var maxCollision: Int?
        var hasFallbackCollision = false
        for fileName in taken {
            guard let parsed = parseQuarantineStamp(fileName, prefix: prefix, suffixExt: suffixExt),
                  parsed.stamp == stamp else { continue }
            if let collision = parsed.collision {
                maxCollision = max(maxCollision ?? collision, collision)
            } else {
                hasFallbackCollision = true
            }
        }
        let name = nextQuarantineFileName(prefix: prefix, stamp: stamp, suffixExt: suffixExt,
                                          maxCollision: maxCollision, hasFallbackCollision: hasFallbackCollision,
                                          taken: taken)
        let aside = folder.appending(path: name)
        try move(url, to: aside)
        setExcludedFromBackup(true, at: aside)

        let limit = max(1, maxBackups)
        let quarantined = (try? contents(of: folder)) ?? []
        let others = quarantined.compactMap { file -> (url: URL, parsed: QuarantineStamp)? in
            guard file.lastPathComponent != name,
                  let parsed = parseQuarantineStamp(file.lastPathComponent, prefix: prefix, suffixExt: suffixExt),
                  isRegularFile(file) else {
                return nil
            }
            return (file, parsed)
        }.sorted { lhs, rhs in
            if lhs.parsed.stamp != rhs.parsed.stamp { return lhs.parsed.stamp > rhs.parsed.stamp }
            switch (lhs.parsed.collision, rhs.parsed.collision) {
            case let (left?, right?) where left != right: return left > right
            case (nil, _?): return true
            case (_?, nil): return false
            default: return lhs.url.lastPathComponent > rhs.url.lastPathComponent
            }
        }
        for stale in others.dropFirst(limit - 1) {
            try? remove(stale.url)
        }
        return aside
    }

    private struct QuarantineStamp {
        let stamp: Int
        /// Numeric collision index (`0` for the unsuffixed file), or `nil` for a UUID-suffixed fallback.
        let collision: Int?
    }

    private static func clampedEpochSeconds(_ date: Date) -> Int {
        let raw = date.timeIntervalSince1970
        guard raw.isFinite else { return raw.isNaN ? 0 : (raw > 0 ? Int.max : 0) }
        if raw <= 0 { return 0 }
        if raw >= Double(Int.max) { return Int.max }
        return Int(raw)
    }

    private static func nextQuarantineFileName(prefix: String, stamp: Int, suffixExt: String,
                                               maxCollision: Int?, hasFallbackCollision: Bool,
                                               taken: Set<String>) -> String {
        if !hasFallbackCollision {
            let startCollision: Int?
            if let maxCollision {
                let (next, overflow) = maxCollision.addingReportingOverflow(1)
                startCollision = (!overflow && next <= maxQuarantineCollision) ? next : nil
            } else {
                startCollision = 0
            }
            if var collision = startCollision {
                var candidate = collision == 0
                    ? "\(prefix)\(stamp)\(suffixExt)"
                    : "\(prefix)\(stamp)-\(collision)\(suffixExt)"
                while taken.contains(candidate) {
                    let (next, overflow) = collision.addingReportingOverflow(1)
                    if overflow || next > maxQuarantineCollision {
                        return uniqueFallbackQuarantineFileName(prefix: prefix, stamp: stamp, suffixExt: suffixExt,
                                                                taken: taken)
                    }
                    collision = next
                    candidate = "\(prefix)\(stamp)-\(collision)\(suffixExt)"
                }
                return candidate
            }
        }
        return uniqueFallbackQuarantineFileName(prefix: prefix, stamp: stamp, suffixExt: suffixExt, taken: taken)
    }

    private static func uniqueFallbackQuarantineFileName(prefix: String, stamp: Int, suffixExt: String,
                                                         taken: Set<String>) -> String {
        var candidate = "\(prefix)\(stamp)-\(UUID().uuidString)\(suffixExt)"
        while taken.contains(candidate) {
            candidate = "\(prefix)\(stamp)-\(UUID().uuidString)\(suffixExt)"
        }
        return candidate
    }

    private static func parseQuarantineStamp(_ fileName: String, prefix: String,
                                             suffixExt: String) -> QuarantineStamp? {
        guard fileName.hasPrefix(prefix), fileName.hasSuffix(suffixExt),
              fileName.count >= prefix.count + suffixExt.count else { return nil }
        let middle = fileName.dropFirst(prefix.count).dropLast(suffixExt.count)
        let parts = middle.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        guard let rawStamp = parts.first,
              !rawStamp.isEmpty,
              rawStamp.allSatisfy({ $0.isASCII && $0.isNumber }),
              let parsedStamp = Int(rawStamp)
        else { return nil }
        if parts.count == 1 {
            return QuarantineStamp(stamp: parsedStamp, collision: 0)
        }
        let tail = parts[1]
        if !tail.isEmpty, tail.allSatisfy({ $0.isASCII && $0.isNumber }), let parsed = Int(tail) {
            return QuarantineStamp(stamp: parsedStamp, collision: parsed)
        }
        if UUID(uuidString: String(tail)) != nil {
            return QuarantineStamp(stamp: parsedStamp, collision: nil)
        }
        return nil
    }

    private static func isRegularFile(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
    }

    static func pruneFiles(in folder: URL, matchingPrefix prefix: String, suffix: String, keep: Int) {
        let limit = max(0, keep)
        guard let files = try? contents(of: folder) else { return }
        let matching = files.filter {
            let name = $0.lastPathComponent
            return name.hasPrefix(prefix) && name.hasSuffix(suffix) && isRegularFile($0)
        }.sorted { lhs, rhs in
            let lDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let rDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if lDate != rDate { return lDate > rDate }
            return lhs.lastPathComponent > rhs.lastPathComponent
        }
        for stale in matching.dropFirst(limit) {
            try? remove(stale)
        }
    }

    static func encodeArchive(_ archive: PublicArchive) throws -> Data {
        guard archive.pulls.totalRecordCount >= 32 else {
            return try encoder().encode(archive)
        }
        var skeleton = archive
        skeleton.pulls.setDecodedHistories([:])
        let baseData = try encoder().encode(skeleton)
        if let spliced = FastPullHistoriesEncoder.splice(histories: archive.pulls.rawHistories, into: baseData,
                                                         nestedUnder: nil) {
            return spliced
        }
        return try encoder().encode(archive)
    }

    static func encodeBackup<Envelope: Encodable>(
        _ envelope: Envelope,
        histories: [GameUID: PullHistory],
        clearingHistories: (inout Envelope) -> Void
    ) throws -> Data {
        let totalCount = histories.values.reduce(0) { $0 &+ $1.records.count }
        guard totalCount >= 32 else {
            return try encoder().encode(envelope)
        }
        var skeleton = envelope
        clearingHistories(&skeleton)
        let baseData = try encoder().encode(skeleton)
        if let spliced = FastPullHistoriesEncoder.splice(histories: histories, into: baseData,
                                                         nestedUnder: "archive") {
            return spliced
        }
        return try encoder().encode(envelope)
    }

    static func decodeArchive(_ data: Data) throws(StationPublicStoreError) -> PublicArchive? {
        if data.count >= 4096, let archive = decodeArchiveFastPath(data) {
            return archive
        }
        let decoder = decoder()
        if let archive = try? decoder.decode(PublicArchive.self, from: data) {
            return archive
        }
        if let version = try? decoder.decode(StoreVersionProbe.self, from: data).schemaVersion,
           version > PublicArchive.schemaVersion {
            StationLog.record(.store(.incompatibleArchive))
            throw .newerSchema(found: version, supported: PublicArchive.schemaVersion)
        }
        StationLog.record(.store(.archiveDecodeFailed))
        return nil
    }

    /// Parses `"pulls"."histories"` directly from contiguous UTF-8 bytes so large pull logs skip Foundation's
    /// generic keyed-container / custom-date closure overhead. Falls back to `JSONDecoder` on any unexpected
    /// token, escape sequence, or out-of-range value so error/schema semantics stay identical.
    private static func decodeArchiveFastPath(_ data: Data) -> PublicArchive? {
        guard let extracted = FastPullHistoriesParser.extract(from: data, nestedUnder: nil) else { return nil }
        let patched = patchHistoriesPlaceholder(in: data, range: extracted.range)
        guard var archive = try? decoder().decode(PublicArchive.self, from: patched) else { return nil }
        archive.pulls.setDecodedHistories(extracted.histories)
        return archive
    }

    static func decodeBackupFastPath<Envelope: Decodable>(
        _ data: Data,
        as type: Envelope.Type,
        attaching: (inout Envelope, [GameUID: PullHistory]) -> Bool
    ) -> Envelope? {
        guard data.count >= 4096,
              let extracted = FastPullHistoriesParser.extract(from: data, nestedUnder: "archive")
        else { return nil }
        let patched = patchHistoriesPlaceholder(in: data, range: extracted.range)
        guard var envelope = try? decoder().decode(type, from: patched),
              attaching(&envelope, extracted.histories)
        else { return nil }
        return envelope
    }

    private static func patchHistoriesPlaceholder(in data: Data, range: Range<Int>) -> Data {
        var patched = Data()
        patched.reserveCapacity(data.count - (range.upperBound - range.lowerBound) + 2)
        patched.append(data.prefix(range.lowerBound))
        patched.append(0x7B) // '{'
        patched.append(0x7D) // '}'
        patched.append(data.dropFirst(range.upperBound))
        return patched
    }
}

private enum FastPullHistoriesParser {
    private static let minDateRef = GameClock.supportedInstants.lowerBound.timeIntervalSinceReferenceDate
    private static let maxDateRef = GameClock.supportedInstants.upperBound.timeIntervalSinceReferenceDate

    static func extract(from data: Data, nestedUnder outerKey: StaticString?) -> (range: Range<Int>, histories: [GameUID: PullHistory])? {
        data.withUnsafeBytes { raw in
            guard let ptr = raw.bindMemory(to: UInt8.self).baseAddress else { return nil }
            let count = raw.count
            var i = 0
            skipWS(ptr, count, &i)
            guard let outerKey else {
                return extractFromArchiveObject(ptr, count, &i)
            }
            guard i < count, ptr[i] == 0x7B else { return nil } // '{'
            i &+= 1
            var found: (range: Range<Int>, histories: [GameUID: PullHistory])?
            while true {
                skipWS(ptr, count, &i)
                guard i < count else { return nil }
                if ptr[i] == 0x7D { break } // '}'
                let keyStart = i
                guard skipPlainString(ptr, count, &i) else { return nil }
                let keyEnd = i
                skipWS(ptr, count, &i)
                guard i < count, ptr[i] == 0x3A else { return nil } // ':'
                i &+= 1
                skipWS(ptr, count, &i)
                if equalsLiteral(ptr, keyStart &+ 1, keyEnd &- 1, outerKey) {
                    guard found == nil, let inner = extractFromArchiveObject(ptr, count, &i) else { return nil }
                    found = inner
                } else {
                    guard skipJSONValue(ptr, count, &i) else { return nil }
                }
                skipWS(ptr, count, &i)
                guard i < count else { return nil }
                if ptr[i] == 0x2C { i &+= 1; continue }
                if ptr[i] == 0x7D { break }
                return nil
            }
            return found
        }
    }

    private static func extractFromArchiveObject(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int)
        -> (range: Range<Int>, histories: [GameUID: PullHistory])? {
        guard i < count, ptr[i] == 0x7B else { return nil } // '{'
        i &+= 1

        var foundRange: Range<Int>?
        var foundHistories: [GameUID: PullHistory]?

        while true {
            skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x7D { i &+= 1; break } // '}'
            let keyStart = i
            guard skipPlainString(ptr, count, &i) else { return nil }
            let keyEnd = i
            skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x3A else { return nil } // ':'
            i &+= 1
            skipWS(ptr, count, &i)
            if equalsLiteral(ptr, keyStart &+ 1, keyEnd &- 1, "pulls") {
                guard foundRange == nil else { return nil }
                guard let inner = extractPullsObject(ptr, count, &i) else { return nil }
                foundRange = inner.range
                foundHistories = inner.histories
            } else {
                guard skipJSONValue(ptr, count, &i) else { return nil }
            }
            skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { // ','
                i &+= 1
                continue
            }
            if ptr[i] == 0x7D { i &+= 1; break } // '}'
            return nil
        }
        guard let range = foundRange, let histories = foundHistories, !histories.isEmpty else { return nil }
        return (range, histories)
    }

    private static func extractPullsObject(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int)
        -> (range: Range<Int>, histories: [GameUID: PullHistory])? {
        guard i < count, ptr[i] == 0x7B else { return nil } // '{'
        i &+= 1
        var range: Range<Int>?
        var histories: [GameUID: PullHistory]?
        while true {
            skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x7D { i &+= 1; break } // '}'
            let keyStart = i
            guard skipPlainString(ptr, count, &i) else { return nil }
            let keyEnd = i
            skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x3A else { return nil } // ':'
            i &+= 1
            skipWS(ptr, count, &i)
            if equalsLiteral(ptr, keyStart &+ 1, keyEnd &- 1, "histories") {
                guard range == nil else { return nil }
                let valStart = i
                guard let parsed = parseHistoriesObject(ptr, count, &i) else { return nil }
                range = valStart..<i
                histories = parsed
            } else {
                guard skipJSONValue(ptr, count, &i) else { return nil }
            }
            skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x7D { i &+= 1; break }
            return nil
        }
        guard let range, let histories else { return nil }
        return (range, histories)
    }

    private static func parseHistoriesObject(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int)
        -> [GameUID: PullHistory]? {
        guard i < count, ptr[i] == 0x7B else { return nil } // '{'
        i &+= 1
        var histories: [GameUID: PullHistory] = [:]
        skipWS(ptr, count, &i)
        guard i < count else { return nil }
        if ptr[i] == 0x7D { i &+= 1; return histories }
        while true {
            skipWS(ptr, count, &i)
            guard i < count else { return nil }
            let uidStart = i
            guard skipPlainString(ptr, count, &i) else { return nil }
            let uidEnd = i
            let uidText = decodeUTF8(ptr, uidStart &+ 1, uidEnd &- 1)
            guard let uidText, let uid = GameUID(rawValue: uidText), histories[uid] == nil else { return nil }
            skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x3A else { return nil } // ':'
            i &+= 1
            skipWS(ptr, count, &i)
            guard let history = parsePullHistoryArray(ptr, count, &i) else { return nil }
            histories[uid] = history
            skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x7D { i &+= 1; return histories }
            return nil
        }
    }

    private static func parsePullHistoryArray(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> PullHistory? {
        guard i < count, ptr[i] == 0x5B else { return nil } // '['
        i &+= 1
        skipWS(ptr, count, &i)
        guard i < count else { return nil }
        if ptr[i] == 0x5D { // ']'
            i &+= 1
            return PullHistory()
        }
        var records: [PullRecord] = []
        records.reserveCapacity(min(16_384, max(64, (count &- i) / 200)))
        var cachedNameStart = 0
        var cachedNameLen = 0
        var cachedName = ""

        while true {
            skipWS(ptr, count, &i)
            guard let record = parsePullRecord(ptr, count, &i,
                                               cachedNameStart: &cachedNameStart,
                                               cachedNameLen: &cachedNameLen,
                                               cachedName: &cachedName) else { return nil }
            // Leave duplicate checks and out-of-order histories to PullHistory's decoder.
            if let last = records.last, record.id <= last.id { return nil }
            records.append(record)
            skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x5D {
                i &+= 1
                return PullHistory(validatedSortedUnique: records)
            }
            return nil
        }
    }

    private static func parsePullRecord(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int,
                                        cachedNameStart: inout Int, cachedNameLen: inout Int,
                                        cachedName: inout String) -> PullRecord? {
        guard i < count, ptr[i] == 0x7B else { return nil } // '{'
        i &+= 1
        var seen: UInt8 = 0
        var channel = SignalChannel.exclusive
        var id: UInt64 = 0
        var itemID = 0
        var kind = PullItemKind.agent
        var name = ""
        var rarity = Rarity.unknown
        var time = 0.0

        skipWS(ptr, count, &i)
        guard i < count else { return nil }
        if ptr[i] == 0x7D { return nil }
        while true {
            skipWS(ptr, count, &i)
            guard i < count else { return nil }
            let kStart = i
            guard skipPlainString(ptr, count, &i) else { return nil }
            let kEnd = i
            let keyStart = kStart &+ 1
            let keyLen = (kEnd &- 1) &- keyStart
            skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x3A else { return nil } // ':'
            i &+= 1
            skipWS(ptr, count, &i)

            let previous = seen
            switch keyLen {
            case 2: // "id"
                guard ptr[keyStart] == 0x69, ptr[keyStart &+ 1] == 0x64 else { return nil }
                guard let parsed = parseQuotedUInt64(ptr, count, &i) else { return nil }
                id = parsed
                seen |= 1
            case 4: // "kind" | "name" | "time"
                let c0 = ptr[keyStart]
                if c0 == 0x6B && equalsLiteral(ptr, keyStart, keyStart &+ 4, "kind") {
                    guard let parsed = parsePullItemKind(ptr, count, &i) else { return nil }
                    kind = parsed
                    seen |= 2
                } else if c0 == 0x6E && equalsLiteral(ptr, keyStart, keyStart &+ 4, "name") {
                    let sStart = i
                    guard skipPlainString(ptr, count, &i) else { return nil }
                    let nStart = sStart &+ 1
                    let nLen = (i &- 1) &- nStart
                    if nLen == cachedNameLen && (nLen == 0 || memcmp(ptr + nStart, ptr + cachedNameStart, nLen) == 0) {
                        name = cachedName
                    } else {
                        guard let decoded = decodeUTF8(ptr, nStart, nStart &+ nLen) else { return nil }
                        cachedNameStart = nStart
                        cachedNameLen = nLen
                        cachedName = decoded
                        name = decoded
                    }
                    seen |= 4
                } else if c0 == 0x74 && equalsLiteral(ptr, keyStart, keyStart &+ 4, "time") {
                    guard let parsed = parseDouble(ptr, count, &i),
                          parsed.isFinite, parsed >= minDateRef, parsed < maxDateRef else { return nil }
                    time = parsed
                    seen |= 8
                } else {
                    return nil
                }
            case 6: // "itemID" | "rarity"
                if equalsLiteral(ptr, keyStart, keyStart &+ 6, "itemID") {
                    guard let parsed = parseSignedInt(ptr, count, &i) else { return nil }
                    itemID = parsed
                    seen |= 16
                } else if equalsLiteral(ptr, keyStart, keyStart &+ 6, "rarity") {
                    guard let parsed = parseRarity(ptr, count, &i) else { return nil }
                    rarity = parsed
                    seen |= 32
                } else {
                    return nil
                }
            case 7: // "channel"
                guard equalsLiteral(ptr, keyStart, keyStart &+ 7, "channel") else { return nil }
                guard let rawChannel = parseSignedInt(ptr, count, &i),
                      let parsed = SignalChannel(rawValue: rawChannel) else { return nil }
                channel = parsed
                seen |= 64
            default:
                return nil
            }
            guard seen != previous else { return nil } // Repeated field: defer to JSONDecoder.

            skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x7D { i &+= 1; break }
            return nil
        }

        guard seen == 0x7F else { return nil }
        return PullRecord(id: PullID(rawValue: id), channel: channel, itemID: itemID, name: name,
                          kind: kind, rarity: rarity, time: Date(timeIntervalSinceReferenceDate: time))
    }

    @inline(__always)
    private static func skipWS(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) {
        while i < count {
            let b = ptr[i]
            if b == 0x20 || b == 0x0A || b == 0x0D || b == 0x09 {
                i &+= 1
            } else {
                return
            }
        }
    }

    /// Skips a JSON string that contains no escape sequences or control characters.
    @inline(__always)
    private static func skipPlainString(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> Bool {
        guard i < count, ptr[i] == 0x22 else { return false } // '"'
        i &+= 1
        while i < count {
            let b = ptr[i]
            if b == 0x22 { i &+= 1; return true }
            if b == 0x5C || b < 0x20 { return false } // backslash or unescaped control -> fallback
            i &+= 1
        }
        return false
    }

    @inline(__always)
    private static func parseQuotedUInt64(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> UInt64? {
        guard i < count, ptr[i] == 0x22 else { return nil }
        i &+= 1
        let start = i
        var value: UInt64 = 0
        while i < count {
            let b = ptr[i]
            if b == 0x22 {
                guard i > start else { return nil }
                i &+= 1
                return value
            }
            let d = b &- 0x30
            guard d <= 9 else { return nil }
            let (mul, overflow1) = value.multipliedReportingOverflow(by: 10)
            let (add, overflow2) = mul.addingReportingOverflow(UInt64(d))
            guard !overflow1, !overflow2 else { return nil }
            value = add
            i &+= 1
        }
        return nil
    }

    @inline(__always)
    private static func parseSignedInt(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> Int? {
        guard i < count else { return nil }
        var negative = false
        if ptr[i] == 0x2D { // '-'
            negative = true
            i &+= 1
        }
        let start = i
        var value: UInt64 = 0
        while i < count {
            let d = ptr[i] &- 0x30
            if d > 9 { break }
            let (mul, o1) = value.multipliedReportingOverflow(by: 10)
            let (add, o2) = mul.addingReportingOverflow(UInt64(d))
            guard !o1, !o2 else { return nil }
            value = add
            i &+= 1
        }
        guard i > start else { return nil }
        if i &- start > 1, ptr[start] == 0x30 { return nil } // JSON forbids leading zeros
        if i < count, (ptr[i] == 0x2E || ptr[i] == 0x65 || ptr[i] == 0x45) { return nil }
        if negative {
            guard value <= UInt64(Int.max) + 1 else { return nil }
            return value == UInt64(Int.max) + 1 ? Int.min : -Int(value)
        }
        guard value <= UInt64(Int.max) else { return nil }
        return Int(value)
    }

    @inline(__always)
    private static func parseDouble(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> Double? {
        guard i < count else { return nil }
        let start = i
        var negative = false
        if ptr[i] == 0x2D {
            negative = true
            i &+= 1
        }
        let intStart = i
        var intVal: UInt64 = 0
        var overflow = false
        while i < count {
            let d = ptr[i] &- 0x30
            if d > 9 { break }
            if !overflow {
                let (m, o1) = intVal.multipliedReportingOverflow(by: 10)
                let (a, o2) = m.addingReportingOverflow(UInt64(d))
                if o1 || o2 { overflow = true } else { intVal = a }
            }
            i &+= 1
        }
        guard i > intStart else { return nil }
        if i &- intStart > 1, ptr[intStart] == 0x30 { return nil } // JSON forbids leading zeros
        let isSimpleInt = i == count || (ptr[i] != 0x2E && ptr[i] != 0x65 && ptr[i] != 0x45)
        if isSimpleInt && !overflow && intVal <= 9_007_199_254_740_992 {
            return negative ? -Double(intVal) : Double(intVal)
        }
        if i < count, ptr[i] == 0x2E { // '.'
            i &+= 1
            let fracStart = i
            while i < count, ptr[i] &- 0x30 <= 9 { i &+= 1 }
            guard i > fracStart else { return nil }
        }
        if i < count, (ptr[i] == 0x65 || ptr[i] == 0x45) { // 'e' / 'E'
            i &+= 1
            if i < count, (ptr[i] == 0x2B || ptr[i] == 0x2D) { i &+= 1 }
            let expStart = i
            while i < count, ptr[i] &- 0x30 <= 9 { i &+= 1 }
            guard i > expStart else { return nil }
        }
        let len = i &- start
        guard len < 64 else { return nil }
        var buf: (CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar,
                  CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar,
                  CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar,
                  CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar,
                  CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar,
                  CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar,
                  CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar,
                  CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar) = (
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        return withUnsafeMutableBytes(of: &buf) { rawBuf in
            guard let dst = rawBuf.baseAddress else { return nil }
            memcpy(dst, ptr + start, len)
            rawBuf[len] = 0
            let cPtr = dst.assumingMemoryBound(to: CChar.self)
            var endPtr: UnsafeMutablePointer<CChar>?
            let val = Darwin.strtod(cPtr, &endPtr)
            guard let endPtr, endPtr - cPtr == len else { return nil }
            return val
        }
    }

    @inline(__always)
    private static func parsePullItemKind(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> PullItemKind? {
        let sStart = i
        guard skipPlainString(ptr, count, &i) else { return nil }
        let start = sStart &+ 1
        let len = (i &- 1) &- start
        if len == 5 && equalsLiteral(ptr, start, start &+ 5, "agent") { return .agent }
        if len == 7 && equalsLiteral(ptr, start, start &+ 7, "wEngine") { return .wEngine }
        if len == 7 && equalsLiteral(ptr, start, start &+ 7, "bangboo") { return .bangboo }
        return nil
    }

    @inline(__always)
    private static func parseRarity(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> Rarity? {
        let sStart = i
        guard skipPlainString(ptr, count, &i) else { return nil }
        let start = sStart &+ 1
        let len = (i &- 1) &- start
        if len == 1 {
            switch ptr[start] {
            case 0x41: return .a // 'A'
            case 0x42: return .b // 'B'
            case 0x53: return .s // 'S'
            case 0x3F: return .unknown // '?'
            default: return nil
            }
        }
        return nil
    }

    @inline(__always)
    private static func decodeUTF8(_ ptr: UnsafePointer<UInt8>, _ start: Int, _ end: Int) -> String? {
        let len = end &- start
        if len == 0 { return "" }
        var isASCII = true
        var k = start
        while k < end {
            if ptr[k] >= 0x80 { isASCII = false; break }
            k &+= 1
        }
        if isASCII {
            return String(decoding: UnsafeBufferPointer(start: ptr + start, count: len), as: UTF8.self)
        }
        return String(bytes: UnsafeBufferPointer(start: ptr + start, count: len), encoding: .utf8)
    }

    @inline(__always)
    private static func equalsLiteral(_ ptr: UnsafePointer<UInt8>, _ start: Int, _ end: Int, _ literal: StaticString) -> Bool {
        let len = end &- start
        guard len == literal.utf8CodeUnitCount else { return false }
        return memcmp(ptr + start, literal.utf8Start, len) == 0
    }

    private static func skipJSONValue(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> Bool {
        skipWS(ptr, count, &i)
        guard i < count else { return false }
        let b = ptr[i]
        switch b {
        case 0x22: // '"'
            i &+= 1
            while i < count {
                let c = ptr[i]
                if c == 0x22 { i &+= 1; return true }
                if c == 0x5C { i &+= 2; continue }
                i &+= 1
            }
            return false
        case 0x7B, 0x5B: // '{' or '['
            var depth = 0
            while i < count {
                let c = ptr[i]
                if c == 0x22 {
                    i &+= 1
                    while i < count {
                        let sc = ptr[i]
                        if sc == 0x22 { i &+= 1; break }
                        if sc == 0x5C { i &+= 2; continue }
                        i &+= 1
                    }
                    continue
                }
                if c == 0x7B || c == 0x5B {
                    depth &+= 1
                } else if c == 0x7D || c == 0x5D {
                    depth &-= 1
                    if depth == 0 { i &+= 1; return true }
                }
                i &+= 1
            }
            return false
        default:
            let start = i
            while i < count {
                let c = ptr[i]
                if c == 0x2C || c == 0x7D || c == 0x5D || c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09 {
                    break
                }
                i &+= 1
            }
            return i > start
        }
    }
    static func findEmptyHistoriesRange(in data: Data, nestedUnder outerKey: StaticString?) -> (range: Range<Int>, indent: Int)? {
        data.withUnsafeBytes { raw in
            guard let ptr = raw.bindMemory(to: UInt8.self).baseAddress else { return nil }
            let count = raw.count
            var i = 0
            skipWS(ptr, count, &i)
            if let outerKey {
                guard i < count, ptr[i] == 0x7B else { return nil }
                i &+= 1
                while true {
                    skipWS(ptr, count, &i)
                    guard i < count else { return nil }
                    if ptr[i] == 0x7D { return nil }
                    let keyStart = i
                    guard skipPlainString(ptr, count, &i) else { return nil }
                    let keyEnd = i
                    skipWS(ptr, count, &i)
                    guard i < count, ptr[i] == 0x3A else { return nil }
                    i &+= 1
                    skipWS(ptr, count, &i)
                    if equalsLiteral(ptr, keyStart &+ 1, keyEnd &- 1, outerKey) {
                        return findEmptyHistoriesInArchive(ptr, count, &i)
                    }
                    guard skipJSONValue(ptr, count, &i) else { return nil }
                    skipWS(ptr, count, &i)
                    guard i < count else { return nil }
                    if ptr[i] == 0x2C { i &+= 1; continue }
                    return nil
                }
            }
            return findEmptyHistoriesInArchive(ptr, count, &i)
        }
    }

    private static func findEmptyHistoriesInArchive(_ ptr: UnsafePointer<UInt8>, _ count: Int,
                                                    _ i: inout Int) -> (range: Range<Int>, indent: Int)? {
        guard i < count, ptr[i] == 0x7B else { return nil }
        i &+= 1
        while true {
            skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x7D { return nil }
            let keyStart = i
            guard skipPlainString(ptr, count, &i) else { return nil }
            let keyEnd = i
            skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x3A else { return nil }
            i &+= 1
            skipWS(ptr, count, &i)
            if equalsLiteral(ptr, keyStart &+ 1, keyEnd &- 1, "pulls") {
                return findEmptyHistoriesInPulls(ptr, count, &i)
            }
            guard skipJSONValue(ptr, count, &i) else { return nil }
            skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            return nil
        }
    }

    private static func findEmptyHistoriesInPulls(_ ptr: UnsafePointer<UInt8>, _ count: Int,
                                                  _ i: inout Int) -> (range: Range<Int>, indent: Int)? {
        guard i < count, ptr[i] == 0x7B else { return nil }
        i &+= 1
        while true {
            skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x7D { return nil }
            let keyStart = i
            guard skipPlainString(ptr, count, &i) else { return nil }
            let keyEnd = i
            skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x3A else { return nil }
            i &+= 1
            skipWS(ptr, count, &i)
            if equalsLiteral(ptr, keyStart &+ 1, keyEnd &- 1, "histories") {
                let valStart = i
                guard i < count, ptr[i] == 0x7B else { return nil }
                i &+= 1
                skipWS(ptr, count, &i)
                guard i < count, ptr[i] == 0x7D else { return nil }
                i &+= 1
                var indent = 0
                var back = keyStart &- 1
                while back >= 0 && ptr[back] == 0x20 {
                    indent &+= 1
                    back &-= 1
                }
                return (valStart..<i, indent)
            }
            guard skipJSONValue(ptr, count, &i) else { return nil }
            skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            return nil
        }
    }
}

private enum FastPullHistoriesEncoder {
    private static let minDateRef = GameClock.supportedInstants.lowerBound.timeIntervalSinceReferenceDate
    private static let maxDateRef = GameClock.supportedInstants.upperBound.timeIntervalSinceReferenceDate
    private static let hexDigits: [UInt8] = Array("0123456789abcdef".utf8)

    static func splice(histories: [GameUID: PullHistory], into baseData: Data, nestedUnder outerKey: StaticString?) -> Data? {
        guard !histories.isEmpty,
              let location = FastPullHistoriesParser.findEmptyHistoriesRange(in: baseData, nestedUnder: outerKey) else {
            return nil
        }
        let sortedUIDs = histories.keys.sorted { $0.rawValue < $1.rawValue }
        var totalRecords = 0
        for uid in sortedUIDs {
            totalRecords &+= histories[uid]?.records.count ?? 0
        }
        let estimatedHistoriesBytes = totalRecords * 220 + sortedUIDs.count * 48 + 32
        var out: [UInt8] = []
        out.reserveCapacity(baseData.count + estimatedHistoriesBytes)

        baseData.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            out.append(contentsOf: bytes[..<location.range.lowerBound])
        }

        let baseIndent = location.indent
        let uidIndent = Array(repeating: UInt8(0x20), count: baseIndent + 2)
        let recIndent = Array(repeating: UInt8(0x20), count: baseIndent + 4)
        let fieldIndent = Array(repeating: UInt8(0x20), count: baseIndent + 6)
        let closeIndent = Array(repeating: UInt8(0x20), count: baseIndent)

        let pfxChannel = fieldIndent + Array(#""channel" : "#.utf8)
        let pfxID = fieldIndent + Array(#""id" : ""#.utf8)
        let pfxItemID = fieldIndent + Array(#""itemID" : "#.utf8)
        let pfxKind = fieldIndent + Array(#""kind" : ""#.utf8)
        let pfxName = fieldIndent + Array(#""name" : ""#.utf8)
        let pfxRarity = fieldIndent + Array(#""rarity" : ""#.utf8)
        let pfxTime = fieldIndent + Array(#""time" : "#.utf8)
        let recOpen = recIndent + [0x7B, 0x0A]
        let recCloseComma = recIndent + [0x7D, 0x2C, 0x0A]
        let recCloseEnd = recIndent + [0x7D, 0x0A]

        let kindAgent = Array("agent".utf8)
        let kindWEngine = Array("wEngine".utf8)
        let kindBangboo = Array("bangboo".utf8)

        out.append(0x7B) // '{'
        out.append(0x0A) // '\n'
        for (uidIdx, uid) in sortedUIDs.enumerated() {
            guard let history = histories[uid] else { continue }
            out.append(contentsOf: uidIndent)
            out.append(0x22)
            out.append(contentsOf: uid.rawValue.utf8)
            out.append(0x22)
            out.append(0x20)
            out.append(0x3A)
            out.append(0x20)
            out.append(0x5B) // '['
            let records = history.records
            if records.isEmpty {
                out.append(0x0A)
                out.append(0x0A)
                out.append(contentsOf: uidIndent)
                out.append(0x5D) // ']'
            } else {
                out.append(0x0A)
                for (recIdx, rec) in records.enumerated() {
                    let ref = rec.time.timeIntervalSinceReferenceDate
                    guard ref.isFinite, ref >= minDateRef, ref < maxDateRef else { return nil }
                    out.append(contentsOf: recOpen)

                    // "channel" : <int>,
                    out.append(contentsOf: pfxChannel)
                    appendInt(rec.channel.rawValue, to: &out)
                    out.append(0x2C); out.append(0x0A)

                    // "id" : "<uint64>",
                    out.append(contentsOf: pfxID)
                    appendUInt64(rec.id.rawValue, to: &out)
                    out.append(0x22); out.append(0x2C); out.append(0x0A)

                    // "itemID" : <int>,
                    out.append(contentsOf: pfxItemID)
                    appendInt(rec.itemID, to: &out)
                    out.append(0x2C); out.append(0x0A)

                    // "kind" : "<kind>",
                    out.append(contentsOf: pfxKind)
                    switch rec.kind {
                    case .agent: out.append(contentsOf: kindAgent)
                    case .wEngine: out.append(contentsOf: kindWEngine)
                    case .bangboo: out.append(contentsOf: kindBangboo)
                    }
                    out.append(0x22); out.append(0x2C); out.append(0x0A)

                    // "name" : "<escaped>",
                    out.append(contentsOf: pfxName)
                    appendEscapedString(rec.name, to: &out)
                    out.append(0x22); out.append(0x2C); out.append(0x0A)

                    // "rarity" : "<rarity>",
                    out.append(contentsOf: pfxRarity)
                    switch rec.rarity {
                    case .s: out.append(0x53)
                    case .a: out.append(0x41)
                    case .b: out.append(0x42)
                    case .unknown: out.append(0x3F)
                    }
                    out.append(0x22); out.append(0x2C); out.append(0x0A)

                    // "time" : <double>
                    out.append(contentsOf: pfxTime)
                    let trunc = ref.rounded(.towardZero)
                    if trunc == ref, let whole = Int64(exactly: trunc) {
                        appendInt64(whole, to: &out)
                    } else {
                        out.append(contentsOf: String(ref).utf8)
                    }
                    out.append(0x0A)

                    if recIdx + 1 < records.count {
                        out.append(contentsOf: recCloseComma)
                    } else {
                        out.append(contentsOf: recCloseEnd)
                    }
                }
                out.append(contentsOf: uidIndent)
                out.append(0x5D) // ']'
            }
            if uidIdx + 1 < sortedUIDs.count { out.append(0x2C) }
            out.append(0x0A)
        }
        out.append(contentsOf: closeIndent)
        out.append(0x7D) // '}'

        baseData.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            out.append(contentsOf: bytes[location.range.upperBound...])
        }
        return Data(out)
    }

    @inline(__always)
    private static func appendUInt64(_ value: UInt64, to out: inout [UInt8]) {
        if value < 10 {
            out.append(UInt8(value) &+ 0x30)
            return
        }
        var buf: (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                  UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                  UInt8, UInt8, UInt8, UInt8) = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        var v = value
        var idx = 20
        withUnsafeMutableBytes(of: &buf) { raw in
            while v > 0 {
                idx &-= 1
                raw[idx] = UInt8(v % 10) &+ 0x30
                v /= 10
            }
            out.append(contentsOf: raw[idx..<20])
        }
    }

    @inline(__always)
    private static func appendInt(_ value: Int, to out: inout [UInt8]) {
        if value < 0 {
            out.append(0x2D)
            appendUInt64(UInt64(value.magnitude), to: &out)
        } else {
            appendUInt64(UInt64(value), to: &out)
        }
    }

    @inline(__always)
    private static func appendInt64(_ value: Int64, to out: inout [UInt8]) {
        if value < 0 {
            out.append(0x2D)
            appendUInt64(UInt64(value.magnitude), to: &out)
        } else {
            appendUInt64(UInt64(value), to: &out)
        }
    }

    @inline(__always)
    private static func appendEscapedString(_ string: String, to out: inout [UInt8]) {
        for b in string.utf8 {
            if b == 0x22 { // '"'
                out.append(0x5C); out.append(0x22)
            } else if b == 0x5C { // '\'
                out.append(0x5C); out.append(0x5C)
            } else if b < 0x20 {
                switch b {
                case 0x08: out.append(0x5C); out.append(0x62)
                case 0x0C: out.append(0x5C); out.append(0x66)
                case 0x0A: out.append(0x5C); out.append(0x6E)
                case 0x0D: out.append(0x5C); out.append(0x72)
                case 0x09: out.append(0x5C); out.append(0x74)
                default:
                    out.append(0x5C); out.append(0x75); out.append(0x30); out.append(0x30)
                    out.append(hexDigits[Int(b >> 4)])
                    out.append(hexDigits[Int(b & 0x0F)])
                }
            } else {
                out.append(b)
            }
        }
    }
}

public struct StoreFileError: Error, Hashable, Sendable {
    public let path: String
    public let code: Int

    init(posix code: Int32, at url: URL) {
        path = url.path
        self.code = Int(code)
    }

    init(_ url: URL, _ error: any Error) {
        path = url.path
        code = (error as NSError).code
    }
}

private struct StoreVersionProbe: Decodable {
    let schemaVersion: Int
}
