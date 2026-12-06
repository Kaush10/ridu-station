import Foundation
import Testing
@testable import StationCore

struct StationDiagnosticsTests {
    @Test func requestDiagnosticsOmitAllRequestDataExceptTheAllowlistedMethod() {
        var request = URLRequest(url: URL(string: "https://example.invalid/1000000042?authkey=fixture-authkey")!)
        request.setValue("ltoken_v2=fixture-cookie", forHTTPHeaderField: "Cookie")
        request.httpBody = Data("1000000042".utf8)
        request.httpMethod = "POST"
        #expect(StationDiagnostics.redactedRequest(request) == "POST")
        request.httpMethod = "fixture-authkey"
        #expect(StationDiagnostics.redactedRequest(request) == "other method")
    }
}
