import XCTest
@testable import GroveCore

final class LocalizationTests: XCTestCase {
    func testPreferenceOrderAndScript() {
        for tag in ["zh-TW", "zh-HK", "zh-Hant-CN"] {
            XCTAssertEqual(AppLanguage.system.resolved([tag]), .traditional)
        }
        XCTAssertEqual(AppLanguage.system.resolved(["zh-CN"]), .simplified)
        XCTAssertEqual(AppLanguage.system.resolved(["fr", "ja-JP", "en"]), .japanese)
        XCTAssertEqual(AppLanguage.system.resolved(["de"]), .english)
        XCTAssertEqual(AppLanguage.simplified.resolved(["en-US"]), .simplified)
    }

    func testArgumentsAreNotTemplates() {
        XCTAssertEqual(AppLanguage.render("{1} {0} {1} {2}", ["{1}", "App"]), "App {1} App {2}")
    }

    func testPersistedIdentifiersRemainStable() throws {
        XCTAssertEqual(try JSONDecoder().decode(MenuMetric.self, from: Data("\"网速\"".utf8)), .speed)
        XCTAssertEqual(MenuMetric.memory.rawValue, "内存")
    }

    func testCatalogCoverageAndSubstitutions() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appending(path: "Resources/Localizable.xcstrings"))
        let catalog = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try XCTUnwrap(catalog["strings"] as? [String: [String: Any]])
        func placeholders(_ value: String) -> [String] {
            value.matches(of: #/\{\d+\}/#).map { String($0.output) }.sorted()
        }
        for (key, entry) in strings {
            let translations = try XCTUnwrap(entry["localizations"] as? [String: [String: [String: String]]])
            for language in AppLanguage.allCases where language != .system {
                let value = try XCTUnwrap(translations[language.rawValue]?["stringUnit"]?["value"], key)
                XCTAssertFalse(value.isEmpty, key)
                XCTAssertEqual(placeholders(value), placeholders(key), key)
            }
        }
        for metric in MenuMetric.allCases { XCTAssertNotNil(strings[metric.rawValue]) }
        let files = try XCTUnwrap(FileManager.default.enumerator(at: root.appending(path: "Sources"),
                                                                 includingPropertiesForKeys: nil))
        for case let url as URL in files where url.pathExtension == "swift" {
            let source = try String(contentsOf: url, encoding: .utf8)
            for match in source.matches(of: #/\bL\("((?:[^"\\]|\\.)*)"/#) {
                let key = String(match.1).replacingOccurrences(of: "\\n", with: "\n")
                XCTAssertNotNil(strings[key], "\(url.lastPathComponent) \(key)")
            }
        }
    }
}
