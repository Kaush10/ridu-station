import Foundation
import Testing
@testable import StationCore

struct StationLogTests {
    @Test func unicodeMatchesCannotBypassHeaderOrSignatureRedaction() {
        for text in ["CooKie: sample", "Dſ: sample", "Baſic\u{a0}abcdefgh",
                     "١٢٣٤٥٦٧٨٩,abc123,abcdefabcdefabcdefabcdefabcdefab"] {
            #expect(StationRedactor.redact(text) == StationRedactor.placeholder)
        }
    }

    @Test func encodedURLFieldsCannotBypassRedaction() throws {
        for raw in [
            "HTTPS://user:pa%40ss@example.test/?%61uthkey=sample&lang=en#%74oken=sample",
            "https://example.test/#%61uthkey%3Dsample",
            "https://example.test/?next=%3Fauthkey%3Dsample&lang=en",
            "https://example.test/%75id/123",
            "https://example.test/uid/%31%32%33",
        ] {
            let safe = StationRedactor.redact(url: try #require(URL(string: raw)))
            #expect(!safe.contains("sample") && !safe.contains("user:") && !safe.contains("123") && !safe.contains("%31"))
            if raw.contains("lang=en") { #expect(safe.contains("lang=en")) }
        }
    }

    @Test func redactsRawAccountDescriptionsAndCredentialURLs() {
        let id = EnkaFixtures.uid.rawValue
        let text = "profile \(id) https://private-user:private-pass@example.test/?lang=en"
        let safe = StationLog.redact(text)
        #expect(!safe.contains(id))
        #expect(!safe.contains("private"))
        #expect(safe.contains("lang=en"))
    }

    @Test func archiveErrorsAndAccountPayloadsStayPrivate() throws {
        let uid = EnkaFixtures.uid
        #expect(!StationRedactor.redact(error: PublicArchiveError.unknownProfile(uid)).contains(uid.rawValue))
        let payload = """
        {"linkedAccount":"private-account","refresh_token":"private-refresh"}
        authkey='private-key'
        {"nickname":"private-player","token":"private-session","email":"private@example.test"}
        Cookie: "private-first"; other=private-second
        """
        #expect(!StationLog.redact(payload).contains("private"))
        let url = try #require(URL(string: "https://example.test/?access_token=private-value&lang=en"))
        let redacted = StationRedactor.redact(url: url)
        #expect(!redacted.contains("private"))
        #expect(redacted.contains("lang=en"))
    }

    @Test func accountMismatchDiagnosticsOmitTheLinkedAccount() {
        let failure = SignalSearchImporter.ImportError.differentAccount(EnkaFixtures.uid)
        #expect(!StationRedactor.redact(error: failure).contains(EnkaFixtures.uid.rawValue))
        #expect(!String(reflecting: failure).contains(EnkaFixtures.uid.rawValue))
    }

    @Test func accountIdentifiersStayOutOfRequestDiagnostics() throws {
        let id = EnkaFixtures.uid.rawValue
        let url = try #require(URL(string: "https://enka.network/api/zzz/uid/\(id)?role_id=\(id)&lang=en"))
        let safe = StationRedactor.redact(url: url)
        #expect(!safe.contains(id))
        #expect(safe.contains("lang=en"))
        let text = """
        GET \(url.absoluteString)&uid=\(id)
        {"game_uid":"\(id)","role_id":\(id)}
        ltuid_v2=\(id); account_id_v2=\(id)
        """
        #expect(!StationLog.redact(text).contains(id))
    }

    @Test func accountFailureDropsTheAssociatedValue() throws {
        let failure = try #require(StationLog.HoYoLABFailure(.sessionExpired(retcode: 1_000_000_042)))
        #expect(failure.requiresAccountAction)
        #expect(failure.message(during: .read(.gameRoles)) == "HoYoLAB gameRoles failed (sessionExpired)")
    }

    @Test(arguments: [
        (HoYoLABError.httpError(1_000_000_042), "httpError"),
        (.maintenance(endsAt: Date(timeIntervalSince1970: 1_000_000_042)), "maintenance"),
        (.offline, "offline"),
    ])
    func networkFailureEmitsOnlyTheOperationAndReason(error: HoYoLABError, reason: String) throws {
        let failure = try #require(StationLog.HoYoLABFailure(error))
        #expect(!failure.requiresAccountAction)
        #expect(failure.message(during: .action(.ledgerDetail)) == "HoYoLAB ledgerDetail failed (\(reason))")
    }

    @Test func cancelledRequestsHaveNoFailureMessage() {
        #expect(StationLog.HoYoLABFailure(.cancelled) == nil)
    }

    @Test func redactorStripsEveryCookieHeaderDSAuthAndAuthkeySecret() {
        let fakeSecrets = [
            "FAKE_LTOKEN_V2_VALUE_987654",
            "FAKE_LTMID_V2_VALUE_543210",
            "FAKE_COOKIE_TOKEN_V2_VALUE_111222",
            "FAKE_ACCOUNT_MID_V2_VALUE_333444",
            "FAKE_SET_COOKIE_VALUE_555666",
            "1796395260,0a1b2c,b69ac2381695bc506210795a20d05bb0",
            "FAKE_BEARER_TOKEN_777888999",
            "FAKE_AUTHKEY_RAW_ABC%2B123%3D%3D",
            "FAKE_AUTHKEY_ENCODED_XYZ",
        ]

        let rawInput = """
        Request failed:
        GET https://public-operation-nap-sg.hoyoverse.com/common/gacha_record/api/getGachaLog?authkey_ver=1&authkey=FAKE_AUTHKEY_RAW_ABC%2B123%3D%3D&lang=en
        Secondary: https://example.test/log?authkey%3DFAKE_AUTHKEY_ENCODED_XYZ&page=1
        Cookie: ltoken_v2=FAKE_LTOKEN_V2_VALUE_987654; ltmid_v2=FAKE_LTMID_V2_VALUE_543210; cookie_token_v2=FAKE_COOKIE_TOKEN_V2_VALUE_111222; account_mid_v2=FAKE_ACCOUNT_MID_V2_VALUE_333444
        Set-Cookie: cookie_token_v2=FAKE_SET_COOKIE_VALUE_555666; Path=/; HttpOnly; Secure
        DS: 1796395260,0a1b2c,b69ac2381695bc506210795a20d05bb0
        Authorization: Bearer FAKE_BEARER_TOKEN_777888999
        Detached: ltoken_v2=FAKE_LTOKEN_V2_VALUE_987654 ltmid_v2=FAKE_LTMID_V2_VALUE_543210 cookie_token_v2=FAKE_COOKIE_TOKEN_V2_VALUE_111222 account_mid_v2=FAKE_ACCOUNT_MID_V2_VALUE_333444
        JSON: {"ltoken_v2":"FAKE_LTOKEN_V2_VALUE_987654","ltmid_v2":"FAKE_LTMID_V2_VALUE_543210","cookie_token_v2":"FAKE_COOKIE_TOKEN_V2_VALUE_111222","account_mid_v2":"FAKE_ACCOUNT_MID_V2_VALUE_333444","Cookie":"ltoken_v2=FAKE_LTOKEN_V2_VALUE_987654","Set-Cookie":"cookie_token_v2=FAKE_SET_COOKIE_VALUE_555666","DS":"1796395260,0a1b2c,b69ac2381695bc506210795a20d05bb0","Authorization":"Bearer FAKE_BEARER_TOKEN_777888999","authkey":"FAKE_AUTHKEY_RAW_ABC%2B123%3D%3D"}
        """

        let redacted = StationLog.redact(rawInput)
        for secret in fakeSecrets {
            #expect(!redacted.contains(secret), "Leaked secret: \(secret)\nOutput:\n\(redacted)")
        }
        let sensitiveTokens = [
            "ltoken_v2", "ltmid_v2", "cookie_token_v2", "account_mid_v2",
            "Set-Cookie:", "Cookie:", "DS:", "Authorization:", "authkey=", "authkey%3D",
        ]
        for token in sensitiveTokens {
            #expect(!redacted.localizedCaseInsensitiveContains(token), "Leaked token: \(token)\nOutput:\n\(redacted)")
        }
        // Safe query parameters and non-secret text survive redaction.
        #expect(redacted.contains("authkey_ver=1"))
        #expect(redacted.contains("lang=en"))
        #expect(redacted.contains(StationRedactor.placeholder))
    }

    @Test func urlRedactionStripsAuthkeyAndCredentialsWhileKeepingSafeQuery() throws {
        let url = try #require(URL(string: "https://user:pass@public-operation-nap-sg.hoyoverse.com/common/gacha_record/api/getGachaLog?authkey_ver=1&authkey=SECRET_AUTHKEY_123&ltoken_v2=SECRET_LTOKEN&lang=en"))
        let redacted = StationRedactor.redact(url: url)
        #expect(!redacted.contains("SECRET_AUTHKEY_123"))
        #expect(!redacted.contains("SECRET_LTOKEN"))
        #expect(!redacted.contains("authkey="))
        #expect(!redacted.contains("ltoken_v2"))
        #expect(!redacted.contains("user:pass"))
        #expect(redacted.contains("authkey_ver=1"))
        #expect(redacted.contains("lang=en"))
    }

    @Test func hoYoLABAndEnkaErrorDescriptionsAreCleanAndNeverExposeSecrets() {
        let hoYoErrors: [HoYoLABError] = [
            .sessionExpired(retcode: 10001),
            .chroniclePrivate(retcode: 10102),
            .captchaRequired(retcode: 1034),
            .maintenance(endsAt: Date(timeIntervalSince1970: 1_796_395_260)),
            .offline,
            .rateLimited,
            .httpError(502),
            .decodeError,
            .cancelled,
        ]
        for error in hoYoErrors {
            let texts = [String(describing: error), String(reflecting: error), error.localizedDescription]
            for text in texts {
                #expect(!text.isEmpty)
                #expect(StationRedactor.redact(text) == text)
            }
        }

        let enkaErrors: [EnkaError] = [
            .invalidUID, .playerNotFound, .unavailable, .rateLimited,
            .serverError(status: 503), .unexpectedStatus(418), .offline,
            .network(.timedOut), .malformedResponse,
        ]
        for error in enkaErrors {
            let texts = [String(describing: error), String(reflecting: error), error.localizedDescription]
            for text in texts {
                #expect(!text.isEmpty)
                #expect(StationRedactor.redact(text) == text)
            }
        }
    }

    @Test func redactorRedactsTruncatedAndUnterminatedJSONSecretsIdenticallyToRegexPath() {
        let cases: [(ascii: String, expected: String)] = [
            (#"{"ltoken_v2": "v2_secret_truncated"#, #"{"[REDACTED]":"[REDACTED]""#),
            (#"{"cookie": "ltuid_v2=1; ltoken_v2=abc, other: 1}"#, #"{"[REDACTED]":"[REDACTED]", other: 1}"#),
            (#"{"cookie": "ltuid_v2=1; ltoken_v2=abc, "other": 1}"#, #"{"[REDACTED]":"[REDACTED]"other": 1}"#),
            ("{\"ltoken_v2\": \"v2_secret_line1\nnext_line", "{\"[REDACTED]\":\"[REDACTED]\"\nnext_line"),
        ]
        for (ascii, expected) in cases {
            let asciiResult = StationRedactor.redact(ascii)
            let unicodeResult = StationRedactor.redact("\u{00E9} " + ascii)
            #expect(asciiResult == expected)
            #expect(unicodeResult == "\u{00E9} " + expected)
            #expect(!asciiResult.contains("v2_secret"))
            #expect(!asciiResult.contains("ltoken_v2"))
        }
    }
}
