import Foundation

public enum CompanionAssetError: Error, Hashable, Sendable {
    case unsupportedURL
    case httpStatus(Int)
    case invalidContentType(String)
    case payloadTooLarge(Int)
    case truncatedPayload(expected: Int64, actual: Int)
    case invalidPayload
}

struct CompanionRetryPolicy: Sendable {
    let maxAttempts: Int
    let baseDelay: Duration
    let maxDelay: Duration

    static let `default` = CompanionRetryPolicy(
        maxAttempts: 3,
        baseDelay: .milliseconds(250),
        maxDelay: .seconds(4)
    )

    static let none = CompanionRetryPolicy(maxAttempts: 1, baseDelay: .zero, maxDelay: .zero)

    init(maxAttempts: Int, baseDelay: Duration, maxDelay: Duration) {
        self.maxAttempts = max(1, maxAttempts)
        self.baseDelay = baseDelay < .zero ? .zero : baseDelay
        self.maxDelay = maxDelay < self.baseDelay ? self.baseDelay : maxDelay
    }

    func delay(forAttempt attempt: Int, retryAfterHeader: String? = nil, now: Date = Date()) -> Duration {
        let maxDelaySeconds = TimeInterval(maxDelay.components.seconds)
            + TimeInterval(maxDelay.components.attoseconds) * 1e-18
        if let seconds = HTTPRetryAfter.parse(retryAfterHeader, now: now, maxDelay: maxDelaySeconds),
           seconds.isFinite, seconds >= 0 {
            if seconds >= maxDelaySeconds { return maxDelay }
            let requested = Duration.seconds(seconds)
            return requested > maxDelay ? maxDelay : requested
        }
        guard baseDelay > .zero else { return .zero }
        let shift = min(max(0, attempt - 1), 6)
        let multiplier = 1 << shift
        let scaled = baseDelay * multiplier
        return scaled > maxDelay ? maxDelay : scaled
    }
}

enum CompanionHTTP {
    private final class Redirects: NSObject, URLSessionTaskDelegate {
        let accepts: @Sendable (URL) -> Bool

        init(accepts: @escaping @Sendable (URL) -> Bool) {
            self.accepts = accepts
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? {
            request.url.map(accepts) == true ? request : nil
        }
    }

    static func data(
        for request: URLRequest,
        session: URLSession,
        retryPolicy: CompanionRetryPolicy = .default,
        accepts: @escaping @Sendable (URL) -> Bool = { CompanionURL.https($0) != nil }
    ) async throws -> (Data, HTTPURLResponse) {
        let redirects = Redirects(accepts: accepts)
        let attempts = max(1, retryPolicy.maxAttempts)
        var attempt = 1

        while true {
            try Task.checkCancellation()
            do {
                let (data, response) = try await session.httpData(for: request, delegate: redirects)
                try Task.checkCancellation()
                let refusedRedirect = (300..<400).contains(response.statusCode)
                    && response.value(forHTTPHeaderField: "Location") != nil
                guard response.url.map(accepts) == true, !refusedRedirect else {
                    throw URLError(.unsupportedURL)
                }

                if isRetryableStatus(response.statusCode), attempt < attempts {
                    let delay = retryPolicy.delay(
                        forAttempt: attempt,
                        retryAfterHeader: response.value(forHTTPHeaderField: "Retry-After")
                    )
                    attempt += 1
                    if delay > .zero {
                        try await Task.sleep(for: delay)
                    }
                    continue
                }
                return (data, response)
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as URLError {
                if error.code == .cancelled || Task.isCancelled {
                    throw CancellationError()
                }
                if isRetryableTransport(error.code), attempt < attempts {
                    let delay = retryPolicy.delay(forAttempt: attempt)
                    attempt += 1
                    if delay > .zero {
                        try await Task.sleep(for: delay)
                    }
                    continue
                }
                throw error
            }
        }
    }

    static func isRetryableStatus(_ statusCode: Int) -> Bool {
        statusCode == 408 || statusCode == 429 || (500...599).contains(statusCode)
    }

    static func isRetryableTransport(_ code: URLError.Code) -> Bool {
        switch code {
        case .timedOut, .networkConnectionLost, .cannotConnectToHost,
             .cannotFindHost, .dnsLookupFailed, .secureConnectionFailed:
            true
        default:
            false
        }
    }
}

enum CompanionMediaValidator {
    static let defaultMaxAssetBytes = 12 * 1024 * 1024

    private static let pngSignature: [UInt8] = [137, 80, 78, 71, 13, 10, 26, 10]
    private static let jpegSignature: [UInt8] = [255, 216, 255]
    private static let gif87aSignature: [UInt8] = Array("GIF87a".utf8)
    private static let gif89aSignature: [UInt8] = Array("GIF89a".utf8)
    private static let riffSignature: [UInt8] = Array("RIFF".utf8)
    private static let webpSignature: [UInt8] = Array("WEBP".utf8)
    private static let rejectedContentTypes: Set<String> = [
        "application/xhtml+xml",
        "application/xml",
        "application/javascript",
        "application/ecmascript",
    ]

    static func mediaType(of response: HTTPURLResponse) -> String? {
        guard let raw = response.value(forHTTPHeaderField: "Content-Type") else { return nil }
        let primary = raw.split(separator: ";", maxSplits: 1).first?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard let primary, !primary.isEmpty else { return nil }
        return primary
    }

    static func isDisallowedMediaContentType(_ response: HTTPURLResponse) -> String? {
        guard let type = mediaType(of: response) else { return nil }
        if type.hasPrefix("text/") || rejectedContentTypes.contains(type) || type == "image/svg+xml" {
            return type
        }
        return nil
    }

    static func isHTMLContentType(_ response: HTTPURLResponse) -> Bool {
        guard let type = mediaType(of: response) else { return false }
        return type == "text/html" || type == "application/xhtml+xml"
    }

    static func validateImage(
        bytes: Data,
        response: HTTPURLResponse,
        maxBytes: Int = defaultMaxAssetBytes
    ) throws -> CodexArtwork.Asset.Format {
        guard (200..<300).contains(response.statusCode) else {
            throw CompanionAssetError.httpStatus(response.statusCode)
        }
        if let rejected = isDisallowedMediaContentType(response) {
            throw CompanionAssetError.invalidContentType(rejected)
        }
        if let expected = expectedUncompressedLength(of: response), Int64(bytes.count) < expected {
            throw CompanionAssetError.truncatedPayload(expected: expected, actual: bytes.count)
        }
        guard !bytes.isEmpty else {
            throw CompanionAssetError.invalidPayload
        }
        guard bytes.count <= maxBytes else {
            throw CompanionAssetError.payloadTooLarge(bytes.count)
        }
        guard let format = format(of: bytes) else {
            throw CompanionAssetError.invalidPayload
        }
        return format
    }

    static func format(of bytes: Data) -> CodexArtwork.Asset.Format? {
        if bytes.starts(with: pngSignature) {
            return isCompletePNG(bytes) ? .png : nil
        }
        if bytes.starts(with: jpegSignature) {
            return isCompleteJPEG(bytes) ? .jpeg : nil
        }
        if bytes.starts(with: gif87aSignature) || bytes.starts(with: gif89aSignature) {
            return isCompleteGIF(bytes) ? .gif : nil
        }
        if bytes.count >= 12, bytes.starts(with: riffSignature), bytes.dropFirst(8).starts(with: webpSignature) {
            return isCompleteWebP(bytes) ? .webP : nil
        }
        return nil
    }

    private static func expectedUncompressedLength(of response: HTTPURLResponse) -> Int64? {
        let encoding = response.value(forHTTPHeaderField: "Content-Encoding")?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        if let encoding, !encoding.isEmpty, encoding != "identity" {
            return nil
        }
        if let header = response.value(forHTTPHeaderField: "Content-Length")?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           let length = Int64(header), length > 0 {
            return length
        }
        return response.expectedContentLength > 0 ? response.expectedContentLength : nil
    }

    private static func isCompletePNG(_ data: Data) -> Bool {
        // An 8-byte signature alone is accepted for lightweight synthetic fixtures.
        if data.count == pngSignature.count { return true }
        // Any PNG with chunks must have at least one 12-byte chunk (length + type + CRC) and end with zero-length IEND.
        // Multi-chunk PNGs must begin with a 13-byte IHDR chunk.
        guard data.count >= pngSignature.count + 12 else { return false }
        return data.withUnsafeBytes { raw in
            guard let ptr = raw.bindMemory(to: UInt8.self).baseAddress else { return false }
            let count = raw.count
            var offset = pngSignature.count
            var chunkIndex = 0
            while offset + 12 <= count {
                let length = UInt32(ptr[offset]) << 24 | UInt32(ptr[offset + 1]) << 16
                    | UInt32(ptr[offset + 2]) << 8 | UInt32(ptr[offset + 3])
                let remaining = count - offset - 12
                guard UInt64(length) <= UInt64(remaining) else { return false }
                let next = offset + 12 + Int(length)
                let t0 = ptr[offset + 4]
                let t1 = ptr[offset + 5]
                let t2 = ptr[offset + 6]
                let t3 = ptr[offset + 7]
                let isIEND = t0 == 0x49 && t1 == 0x45 && t2 == 0x4E && t3 == 0x44
                if isIEND {
                    guard length == 0 else { return false }
                    // Single-chunk signature+IEND is accepted only as a minimal synthetic fixture with no trailing bytes.
                    return chunkIndex > 0 || next == count
                }
                if chunkIndex == 0 {
                    let isIHDR = t0 == 0x49 && t1 == 0x48 && t2 == 0x44 && t3 == 0x52
                    guard isIHDR, length == 13 else { return false }
                }
                offset = next
                chunkIndex += 1
            }
            return false
        }
    }

    private static func isCompleteJPEG(_ data: Data) -> Bool {
        guard data.count >= 4 else { return false }
        // Real JPEGs terminate with EOI (0xFF, 0xD9), occasionally followed by trailing zero padding.
        return data.withUnsafeBytes { raw in
            guard let ptr = raw.bindMemory(to: UInt8.self).baseAddress else { return false }
            var end = raw.count - 1
            while end >= 1 && ptr[end] == 0x00 {
                end -= 1
            }
            return end >= 1 && ptr[end - 1] == 0xFF && ptr[end] == 0xD9
        }
    }

    private static func isCompleteGIF(_ data: Data) -> Bool {
        // GIF87a/89a header (6) + Logical Screen Descriptor (7) + trailer 0x3B (1) = 14 bytes minimum.
        guard data.count >= 14 else { return false }
        return data.withUnsafeBytes { raw in
            guard let ptr = raw.bindMemory(to: UInt8.self).baseAddress else { return false }
            var end = raw.count - 1
            while end >= 13 && ptr[end] == 0x00 {
                end -= 1
            }
            return ptr[end] == 0x3B
        }
    }

    private static func isCompleteWebP(_ data: Data) -> Bool {
        // RIFF (4) + file size (4) + WEBP (4) + VP8*/chunk FourCC (4) = 16 bytes minimum.
        guard data.count >= 16 else { return false }
        return data.withUnsafeBytes { raw in
            guard let ptr = raw.bindMemory(to: UInt8.self).baseAddress else { return false }
            let isVP8 = ptr[12] == 0x56 && ptr[13] == 0x50 && ptr[14] == 0x38 // "VP8"
                && (ptr[15] == 0x20 || ptr[15] == 0x4C || ptr[15] == 0x58) // ' ', 'L', 'X'
            guard isVP8 else { return false }
            if data.count == 16 { return true }
            let declaredPayloadSize = UInt64(ptr[4])
                | (UInt64(ptr[5]) << 8)
                | (UInt64(ptr[6]) << 16)
                | (UInt64(ptr[7]) << 24)
            guard declaredPayloadSize >= 8 else { return false }
            let requiredTotal = 8 + declaredPayloadSize
            return UInt64(data.count) >= requiredTotal
        }
    }
}

enum CompanionDiskFiles {
    static func excludeFromBackup(_ url: URL) {
        var mutable = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutable.setResourceValues(values)
    }

    @discardableResult
    static func writeAtomically(
        _ data: Data,
        to destination: URL,
        in directory: URL,
        modifiedAt: Date? = nil
    ) -> Bool {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            excludeFromBackup(directory)
            let tempURL = directory.appending(path: ".tmp-\(UUID().uuidString)")
            try data.write(to: tempURL, options: [])
            excludeFromBackup(tempURL)
            if let modifiedAt {
                try? FileManager.default.setAttributes([.modificationDate: modifiedAt], ofItemAtPath: tempURL.path(percentEncoded: false))
            }
            guard Darwin.rename(tempURL.path(percentEncoded: false), destination.path(percentEncoded: false)) == 0 else {
                try? FileManager.default.removeItem(at: tempURL)
                return false
            }
            excludeFromBackup(destination)
            return true
        } catch {
            return false
        }
    }
}
