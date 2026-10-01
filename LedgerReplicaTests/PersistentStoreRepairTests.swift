import SQLite3
import XCTest
@testable import LedgerReplica

final class PersistentStoreRepairTests: XCTestCase {
    func testRepairBacksUpCommittedWALBeforeChangingBalancesAndIsIdempotent() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("default.store")
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        try exec("""
            PRAGMA journal_mode=WAL;
            CREATE TABLE ZACCOUNT (Z_PK INTEGER PRIMARY KEY, ZID TEXT, ZNAME TEXT, ZOPENINGBALANCEMINOR INTEGER, ZCURRENTBALANCEMINOR INTEGER, Z_OPT INTEGER);
            CREATE TABLE ZLEDGERENTRY (Z_PK INTEGER PRIMARY KEY, ZID TEXT, ZSOURCEIDENTIFIER TEXT, ZSOURCESTATUS INTEGER, ZSTATUSRAW TEXT, ZKINDRAW TEXT, ZCATEGORYNAME TEXT, ZOCCURREDAT REAL, ZACCOUNTDISPLAYTEXT TEXT, Z_OPT INTEGER);
            CREATE TABLE ZPOSTING (Z_PK INTEGER PRIMARY KEY, ZACCOUNT INTEGER, ZENTRY INTEGER, ZACCOUNTIDENTIFIER TEXT, ZENTRYIDENTIFIER TEXT, ZENTRYSTATUSRAW TEXT, ZENTRYKINDRAW TEXT, ZENTRYCATEGORYNAME TEXT, ZOCCURREDAT REAL, ZAMOUNTMINOR INTEGER, Z_OPT INTEGER);
            INSERT INTO ZACCOUNT VALUES (1, 'account', '现金', 9000, 10000, 1);
            INSERT INTO ZLEDGERENTRY VALUES (1, 'entry', 'imported', 1, 'confirmed', 'expense', '餐饮', 0, '', 1);
            INSERT INTO ZPOSTING VALUES (1, 1, 1, NULL, NULL, 'confirmed', 'expense', '餐饮', 0, -1000, 1);
            """, db)
        try PersistentStoreIntegrityRepair.runIfNeeded(defaults: defaults, storeURL: url)
        XCTAssertEqual(try scalar("SELECT ZOPENINGBALANCEMINOR FROM ZACCOUNT", db), 10000)
        XCTAssertEqual(try scalar("SELECT COUNT(*) FROM ZPOSTING", db), 0)
        XCTAssertTrue(defaults.bool(forKey: "icost.sqlite-integrity.v3"))
        let backups = try FileManager.default.contentsOfDirectory(at: directory.appendingPathComponent("IntegrityBackups"), includingPropertiesForKeys: nil)
        XCTAssertEqual(backups.count, 1)
        var backup: OpaquePointer?
        XCTAssertEqual(sqlite3_open(backups[0].path, &backup), SQLITE_OK)
        defer { sqlite3_close(backup) }
        XCTAssertEqual(try scalar("SELECT COUNT(*) FROM ZPOSTING", backup), 1)
        XCTAssertEqual(try scalar("SELECT ZOPENINGBALANCEMINOR FROM ZACCOUNT", backup), 9000)
        try PersistentStoreIntegrityRepair.runIfNeeded(defaults: defaults, storeURL: url)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(at: directory.appendingPathComponent("IntegrityBackups"), includingPropertiesForKeys: nil).filter { $0.pathExtension == "sqlite" }.count, 1)
    }

    func testOlderSchemaIsLeftUntouchedForSwiftDataMigration() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("default.store")
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        try exec("CREATE TABLE sentinel (value INTEGER); INSERT INTO sentinel VALUES (42);", db)
        try PersistentStoreIntegrityRepair.runIfNeeded(defaults: defaults, storeURL: url)
        XCTAssertEqual(try scalar("SELECT value FROM sentinel", db), 42)
        XCTAssertFalse(defaults.bool(forKey: "icost.sqlite-integrity.v3"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appendingPathComponent("IntegrityBackups").path))
    }

    private func exec(_ sql: String, _ db: OpaquePointer?) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
            throw NSError(domain: "SQLiteTest", code: Int(sqlite3_errcode(db)), userInfo: [NSLocalizedDescriptionKey: String(cString: sqlite3_errmsg(db))])
        }
    }
    private func scalar(_ sql: String, _ db: OpaquePointer?) throws -> Int {
        var statement: OpaquePointer?
        XCTAssertEqual(sqlite3_prepare_v2(db, sql, -1, &statement, nil), SQLITE_OK)
        defer { sqlite3_finalize(statement) }
        XCTAssertEqual(sqlite3_step(statement), SQLITE_ROW)
        return Int(sqlite3_column_int64(statement, 0))
    }
}
