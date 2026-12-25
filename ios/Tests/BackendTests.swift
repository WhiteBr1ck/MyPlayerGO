import XCTest
@testable import MyPlayerGO

final class BackendTests: XCTestCase {
    func testStateDecodes() async throws {
        let s = try await Backend.shared.getState()
        XCTAssertFalse(s.gatewayBase.isEmpty)
        XCTAssertFalse(s.settings.language.isEmpty)
    }

    func testErrorsArrive() async {
        do {
            _ = try await Backend.shared.listDirectory("nothing", path: "/")
            XCTFail("no error")
        } catch { XCTAssertFalse(error.localizedDescription.isEmpty) }
    }

    func testEveryTextHasBothLanguages() {
        XCTAssertGreaterThan(StringTable.shared.entries.count, 2000)
        for (key, row) in StringTable.shared.entries {
            XCTAssertEqual(row.count, 2, key)
            XCTAssertFalse(row[0].isEmpty, key) // English may need no word (a counter)
        }
    }

    @MainActor func testPlurals() {
        Language.shared.code = .english
        defer { Language.shared.code = .chinese }
        XCTAssertEqual(L("browser.itemsCount", ["count": 1]), "1 item")
        XCTAssertEqual(L("browser.itemsCount", ["count": 3]), "3 items")
        Language.shared.code = .chinese
        XCTAssertEqual(L("browser.itemsCount", ["count": 3]), "3 项")
    }

    /// A PC of the same account may be set to a language the app's screens don't have.
    @MainActor func testLanguageOfAPC() async throws {
        let model = AppModel.shared, before = model.settings.language
        defer { model.settings.language = before; Language.shared.code = .chinese }
        model.settings.language = "en-US"
        XCTAssertEqual(Language.shared.code, .english)
        model.settings.language = "zh-TW"
        XCTAssertEqual(Language.shared.code, .chinese)
        XCTAssertEqual(model.settings.language, "zh-TW", "the PC's setting stays")
    }

    @MainActor func testExportLeavesSecretsOut() throws {
        let config: [String: Any] = ["servers": [["protocol": "SMB", "host": "nas", "password": "geheim"]], "settings": ["tmdbKey": "geheim", "theme": "dark"], "iptv": ["url": "geheim"]]
        let out = String(decoding: try DataSettings.withoutSecrets(config), as: UTF8.self)
        XCTAssertFalse(out.contains("geheim"))
        XCTAssertTrue(out.contains("nas") && out.contains("dark") && out.contains("needsLogin"))
    }
}
