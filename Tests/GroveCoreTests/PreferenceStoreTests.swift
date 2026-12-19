import XCTest
@testable import GroveCore

final class PreferenceStoreTests: XCTestCase {
    private var directory: URL!
    private var store: PreferenceStore!
    private var file: URL { directory.appendingPathComponent("preferences.json") }

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        store = PreferenceStore(directory: directory)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    func testBackupRotationAndRecovery() throws {
        XCTAssertNil(try store.load())
        var prefs = Preferences()
        prefs.add(Entry(id: "test", path: "/first", policy: .required))
        try store.save(prefs)
        XCTAssertTrue(store.hasBackup)
        prefs.apps[0].path = "/second"
        try store.save(prefs)
        XCTAssertEqual(try store.load()?.apps.first?.path, "/second")
        let damaged = Data("broken".utf8)
        try damaged.write(to: file)
        XCTAssertThrowsError(try store.load())
        XCTAssertThrowsError(try store.save(prefs))
        XCTAssertEqual(try Data(contentsOf: file), damaged)
        XCTAssertEqual(try store.recover(fromBackup: true).apps.first?.path, "/first")
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        let archived = try XCTUnwrap(files.first { $0.lastPathComponent.hasPrefix("preferences.original-") })
        XCTAssertEqual(try Data(contentsOf: archived), damaged)
        try store.save(prefs)
        XCTAssertEqual(try store.load()?.apps.first?.policy, .required)
    }

    func testFailedRecoveryDoesNotReplaceOriginal() throws {
        let damaged = Data("invalid".utf8)
        try damaged.write(to: file)
        XCTAssertFalse(store.hasBackup)
        XCTAssertThrowsError(try store.recover(fromBackup: true))
        XCTAssertEqual(try Data(contentsOf: file), damaged)
        XCTAssertTrue(try store.recover(fromBackup: false).apps.isEmpty)
        try store.save(Preferences())
        XCTAssertTrue(store.hasBackup)
    }

    func testMissingPrimaryWithBackupRequiresRecovery() throws {
        try store.save(Preferences())
        try FileManager.default.removeItem(at: file)
        XCTAssertThrowsError(try store.load())
        XCTAssertThrowsError(try store.save(Preferences()))
        _ = try store.recover(fromBackup: true)
        XCTAssertNotNil(try store.load())
    }

    func testBackupWriteFailureDoesNotReplacePrimaryAndCanRetry() throws {
        try store.save(Preferences())
        let backup = directory.appendingPathComponent("preferences.backup.json")
        try FileManager.default.removeItem(at: backup)
        try FileManager.default.createDirectory(at: backup, withIntermediateDirectories: false)
        var next = Preferences()
        next.add(Entry(id: "new", path: "/new"))
        XCTAssertThrowsError(try store.save(next))
        XCTAssertTrue(try store.load()?.apps.isEmpty == true)
        try FileManager.default.removeItem(at: backup)
        try store.save(next)
        XCTAssertEqual(try store.load()?.apps.first?.id, "new")
    }

    func testLegacyBackupKeepsOriginalBytes() throws {
        let old = Data(#"{"endpoint":{"port":8888,"bypass":"localhost"},"apps":[]}"#.utf8)
        try old.write(to: file)
        try store.ensureBackup()
        try Data().write(to: file)
        XCTAssertEqual(try store.recover(fromBackup: true).proxy.manual.port, 8888)
        XCTAssertEqual(try Data(contentsOf: file), old)
    }
}

extension PreferenceStoreTests {
    func testNoOpSaveKeepsPreviousVersion() throws {
        var prefs = Preferences()
        prefs.proxy.manual.port = 12001
        try store.save(prefs)
        prefs.proxy.manual.port = 12002
        try store.save(prefs)
        try store.save(prefs)
        try Data().write(to: file)
        XCTAssertEqual(try store.recover(fromBackup: true).proxy.manual.port, 12001)
    }

    func testDefaultRecoveryRepairsMissingBackup() throws {
        try Data().write(to: file)
        _ = try store.recover(fromBackup: false)
        XCTAssertTrue(store.hasBackup)
        XCTAssertEqual(try store.load(), Preferences())
    }

    func testInvalidActivePortDoesNotRotateBackup() throws {
        try store.save(Preferences())
        var invalid = Preferences()
        invalid.proxy.manual.port = -1
        XCTAssertThrowsError(try store.save(invalid))
        try JSONEncoder().encode(invalid).write(to: file)
        XCTAssertThrowsError(try store.load())
        XCTAssertEqual(try store.recover(fromBackup: true), Preferences())
    }
}
