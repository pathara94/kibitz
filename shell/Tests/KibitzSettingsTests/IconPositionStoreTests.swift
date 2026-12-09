import Foundation
import XCTest
@testable import KibitzSettings

/// Ticket #14 seam: `IconPositionStore`'s load/save round trip against a
/// real temp file path (never `~/.kibitz/`) -- modeled directly on
/// `SettingsStoreTests`'s pattern (fail-safe on missing/corrupt file,
/// atomic write, parent directory created on demand).
final class IconPositionStoreTests: XCTestCase {
    private func tempPositionPath() -> String {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("kibitz-icon-position-tests-\(UUID().uuidString)")
        return dir.appendingPathComponent("icon-position.json").path
    }

    func testLoadingAMissingFileReturnsNil() {
        let path = tempPositionPath() // never written

        XCTAssertNil(IconPositionStore.load(from: path))
    }

    func testLoadingACorruptFileReturnsNilRatherThanCrashing() throws {
        let path = tempPositionPath()
        try FileManager.default.createDirectory(
            at: URL(fileURLWithPath: path).deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("not valid json at all {{{".utf8).write(to: URL(fileURLWithPath: path))

        XCTAssertNil(IconPositionStore.load(from: path))
    }

    func testSavingThenLoadingRoundTripsThePosition() throws {
        let path = tempPositionPath()
        let original = IconPosition(x: 123.5, y: 678.25)

        try IconPositionStore.save(original, to: path)
        let loaded = IconPositionStore.load(from: path)

        XCTAssertEqual(loaded, original)
    }

    func testSavingCreatesTheParentDirectoryIfNeeded() throws {
        let path = tempPositionPath() // parent dir deliberately not created yet

        try IconPositionStore.save(IconPosition(x: 0, y: 0), to: path)

        XCTAssertTrue(FileManager.default.fileExists(atPath: path))
    }
}
