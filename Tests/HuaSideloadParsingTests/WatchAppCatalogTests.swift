import XCTest
@testable import HuaSideloadParsing

final class WatchAppCatalogTests: XCTestCase {
    // Built step by step: one long expression is too slow to type-check on the CI machine
    private func text(_ s: String) -> [UInt8] {
        let bytes: [UInt8] = Array(s.utf8)
        return [UInt8].bigEndian(UInt32(bytes.count)) + bytes
    }

    private func app(_ files: [(name: String, length: [UInt8], content: [UInt8])]) -> [UInt8] {
        var bytes: [UInt8] = [0xBE]
        bytes += text("com.example.app")
        for file in files {
            bytes += text(file.name)
            bytes += text("")
            bytes += file.length
            bytes += file.content
        }
        return bytes
    }

    func testReadsPackageAndVersion() throws {
        let config = Array(#"{"app":{"version":{"name":"1.2","code":3}}}"#.utf8)
        let length: [UInt8] = [UInt8].bigEndian(UInt32(0)) + [UInt8].bigEndian(UInt32(config.count))
        let parsed = try XCTUnwrap(WatchAppCatalog.parse(app([("config.json", length, config)]), name: "App"))
        XCTAssertEqual(parsed.package, "com.example.app")
        XCTAssertEqual(parsed.version, "1.2")
    }

    // A damaged file can claim any length, up to the largest 64-bit number
    func testHugeFileLengthIsIgnored() throws {
        let huge: [UInt8] = [0x7F] + [UInt8](repeating: 0xFF, count: 7)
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
