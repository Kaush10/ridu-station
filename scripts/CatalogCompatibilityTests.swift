import Foundation
import StationCore
import Testing

// The publisher compiles this probe against the pinned, pre-GAR-34 StationCore sources.
struct CatalogCompatibilityTests {
    @Test func selectCatalogForInstalledReader() throws {
        let env = ProcessInfo.processInfo.environment
        let candidate = try Data(contentsOf: URL(filePath: #require(env["RIDU_VALIDATE_CATALOG_PATH"])))
        let output = URL(filePath: try #require(env["RIDU_LEGACY_CATALOG_PATH"]))
        let previous = try Data(contentsOf: output)
        let installed = try PublicCatalog.decode(previous)
        let message: String
        if let next = try? PublicCatalog.decode(candidate), next.generatedAt >= installed.generatedAt,
           next.generatedAt >= PublicCatalog.bundled.generatedAt {
            try candidate.write(to: output, options: .atomic)
            message = "The installed v1 reader accepted the candidate."
        } else {
            message = "The installed v1 reader retained its last compatible catalog."
        }
        print(message)
        if let summary = env["GITHUB_STEP_SUMMARY"] {
            try (message + "\n").write(toFile: summary, atomically: false, encoding: .utf8)
        }
    }
}
