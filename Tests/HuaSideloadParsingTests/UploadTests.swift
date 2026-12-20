import XCTest
@testable import HuaSideloadParsing

// The watch's side of an upload (FileUpload): asks for the hash, announces the parameters, asks for the file piece by
// piece and reports the result
@MainActor
private final class FakeWatch {
    static let key = [UInt8](repeating: 7, count: 16)
    private let parser = HuaweiPacketParser()
    private(set) var session: HuaweiSession!
    private(set) var files: [[UInt8]] = []
    // How long the watch is silent before it reports the result of the n-th file
    var resultDelays: [Double] = []
    private var size = 0
    private var content: [UInt8] = []
    private let blockSize = 1840

    init() {
        session = HuaweiSession(writeFrame: { [weak self] in self?.receive($0) }, maxWriteLength: { 244 }, log: { _, _ in })
        session.startPaired(link: LinkInfo(HuaweiTLV().with(0x02, .bigEndian(UInt16(244)))), key: Self.key)
    }

    private func reply(_ command: UInt8, _ tlv: HuaweiTLV, after delay: Double = 0) {
        Task {
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            _ = session.receive(HuaweiPacket(serviceId: FileUpload.serviceId, commandId: command, body: tlv.serialize()))
        }
    }

    private func askForBlock() {
        reply(FileUpload.Command.chunkParams, HuaweiTLV().with(0x01, [1]).with(0x02, .bigEndian(UInt32(content.count)))
            .with(0x03, .bigEndian(UInt32(min(blockSize, size - content.count)))))
    }

    private func receive(_ frame: [UInt8]) {
        for case .success(let packet) in parser.feed(frame) {
            var tlv = packet.tlv
            if packet.isEncrypted, let outer = tlv, let iv = outer.value(0x7D), let cipher = outer.value(0x7E),
               let plain = try? HCrypto.cbcDecrypt(cipher, key: Self.key, iv: iv) {
                tlv = try? HuaweiTLV.parse(plain)
            }
            switch packet.commandId {
            case FileUpload.Command.info:
                size = tlv?.int(0x02) ?? 0
                content = []
                reply(FileUpload.Command.info, HuaweiTLV().with(0x7F, .bigEndian(UInt32(FileUpload.success))))
                reply(FileUpload.Command.hash, HuaweiTLV().with(0x01, [1]))
            case FileUpload.Command.hash:
                reply(FileUpload.Command.consult, HuaweiTLV().with(0x01, [1]).with(0x05, .bigEndian(UInt16(230))).with(0x09, [1]))
            case FileUpload.Command.consult:
                askForBlock()
            case FileUpload.Command.chunk:
                content += packet.body.dropFirst(6)     // file id, index, offset
                if content.count == size {
                    let delay = files.count < resultDelays.count ? resultDelays[files.count] : 0
                    files.append(content)
                    reply(FileUpload.Command.result, HuaweiTLV().with(0x01, [1]).with(0x02, [1]), after: delay)
                } else if content.count % blockSize == 0 {
                    askForBlock()
                }
            default:
                break
            }
        }
    }
}

@MainActor
final class UploadTests: XCTestCase {
    private let song = (0..<9000).map { UInt8(truncatingIfNeeded: $0 &* 7) }
    private let other = (0..<5000).map { UInt8(truncatingIfNeeded: $0 &* 13) }

    func testTheWatchGetsTheWholeFile() async throws {
        let watch = FakeWatch()
        var progress: [Double] = []
        try await watch.session.uploadFile(song, name: "song.mp3", type: MusicControl.fileType) { progress.append($0) }
        XCTAssertEqual(watch.files, [song])
        XCTAssertEqual(progress.last, 1)
    }

    // The watch needs almost the whole time to store the first file; that must not count against the second upload
    func testNextUploadIsNotStoppedByThePreviousOne() async throws {
        let watch = FakeWatch()
        watch.session.uploadTimeout = .seconds(0.5)
        watch.resultDelays = [0.35, 0.35]
        try await watch.session.uploadFile(song, name: "1.mp3", type: MusicControl.fileType) { _ in }
        try await watch.session.uploadFile(other, name: "2.mp3", type: MusicControl.fileType) { _ in }
        XCTAssertEqual(watch.files, [song, other])
    }

    func testSilentWatchEndsTheUpload() async throws {
        let watch = FakeWatch()
        watch.session.uploadTimeout = .seconds(0.2)
        watch.resultDelays = [5]
        do {
            try await watch.session.uploadFile(song, name: "1.mp3", type: MusicControl.fileType) { _ in }
            XCTFail("the upload should have timed out")
        } catch HuaweiSessionError.timeout {}
        // The next one can start right away
        try await watch.session.uploadFile(other, name: "2.mp3", type: MusicControl.fileType) { _ in }
        XCTAssertEqual(watch.files, [song, other])
    }

    func testDisconnectEndsTheUpload() async throws {
        let watch = FakeWatch()
        watch.resultDelays = [5]
        Task {
            try? await Task.sleep(for: .milliseconds(100))
            watch.session.reset()
        }
        do {
            try await watch.session.uploadFile(song, name: "1.mp3", type: MusicControl.fileType) { _ in }
            XCTFail("the upload should have ended with the connection")
        } catch HuaweiSessionError.disconnected {}
    }
}
