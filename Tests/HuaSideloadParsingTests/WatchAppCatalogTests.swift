import XCTest
@testable import HuaSideloadParsing

final class WatchAppCatalogTests: XCTestCase {
    private func text(_ s: String) -> [UInt8] { .bigEndian(UInt32(s.utf8.count)) + Array(s.utf8) }

    private func app(_ files: [(name: String, length: [UInt8], content: [UInt8])]) -> [UInt8] {
        [0xBE] + text("com.example.app") + files.flatMap { text($0.name) + text("") + $0.length + $0.content }
    }

    func testReadsPackageAndVersion() throws {
        let config = Array(#"{"app":{"version":{"name":"1.2","code":3}}}"#.utf8)
        let parsed = try XCTUnwrap(WatchAppCatalog.parse(app([("config.json", .bigEndian(UInt32(0)) + .bigEndian(UInt32(config.count)), config)]), name: "App"))
        XCTAssertEqual(parsed.package, "com.example.app")
        XCTAssertEqual(parsed.version, "1.2")
    }

    // A damaged file can claim any length, up to the largest 64-bit number
    func testHugeFileLengthIsIgnored() throws {
        let huge = [0x7F] + [UInt8](repeating: 0xFF, count: 7)
        let parsed = try XCTUnwrap(WatchAppCatalog.parse(app([("config.json", huge, [1, 2, 3])]), name: "App"))
        XCTAssertEqual(parsed.package, "com.example.app")
        XCTAssertEqual(parsed.version, "")
    }

    // The same for a compressed file in a watch face package that claims to be 4 GB
    func testHugeCompressedFileIsIgnored() throws {
        var zip = TestHWT.zip([("watchface.bin", [1, 2, 3, 4])])
        let central = try XCTUnwrap((0..<(zip.count - 4)).first { Array(zip[$0..<($0 + 4)]) == [0x50, 0x4B, 0x01, 0x02] })
        zip[central + 10] = 8                                                   // compressed
        zip.replaceSubrange((central + 24)..<(central + 28), with: [0xFF, 0xFF, 0xFF, 0xFF])    // unpacked size
        XCTAssertNil(try ZipArchive(zip).file("watchface.bin"))
    }
}
