import XCTest
@testable import HuaSideloadParsing

// A watch like the Band 10 in #17: its slice size is 244 bytes, while iOS says a write with response may be 512 bytes.
// A frame over the slice size would go out as a long BLE write, which that watch refuses ("The attribute is not
// long"), so such a frame never reaches this fake watch.
@MainActor
private final class SmallSliceWatch {
    static let key = [UInt8](repeating: 7, count: 16)
    static let sliceSize = 244
    private let parser = HuaweiPacketParser()
    private(set) var session: HuaweiSession!
    private(set) var frameSizes: [Int] = []
    private(set) var agreementFrames = 0
    private(set) var agreements: HuaweiTLV?
    private var framesOfThisPacket = 0

    init() {
        session = HuaweiSession(writeFrame: { [weak self] in self?.receive($0) }, maxWriteLength: { 512 }, log: { _, _ in })
        session.startPaired(link: LinkInfo(HuaweiTLV().with(0x02, .bigEndian(UInt16(Self.sliceSize)))), key: Self.key)
    }

    private func reply(_ packet: HuaweiPacket, _ tlv: HuaweiTLV) {
        Task { _ = session.receive(HuaweiPacket(serviceId: packet.serviceId, commandId: packet.commandId, body: tlv.serialize())) }
    }

    private func receive(_ frame: [UInt8]) {
        frameSizes.append(frame.count)
        guard frame.count <= Self.sliceSize else { return }
        framesOfThisPacket += 1
        for case .success(let packet) in parser.feed(frame) {
            let frames = framesOfThisPacket
            framesOfThisPacket = 0
            var tlv = packet.tlv
            if packet.isEncrypted, let outer = tlv, let iv = outer.value(0x7D), let cipher = outer.value(0x7E),
               let plain = try? HCrypto.cbcDecrypt(cipher, key: Self.key, iv: iv) {
                tlv = try? HuaweiTLV.parse(plain)
            }
            let success = HuaweiTLV().with(0x7F, .bigEndian(UInt32(HuaweiPacket.resultSuccess)))
            switch (packet.serviceId, packet.commandId) {
            case (0x01, 0x03):
                // SupportedCommands: of the three DeviceConfig commands asked, only AcceptAgreement is there
                let list = HuaweiTLV().with(0x02, [PairingSetup.deviceConfig]).with(0x04, [1, 0, 0])
                reply(packet, HuaweiTLV().with(0x81, list.serialize()))
            case (PairingSetup.deviceConfig, PairingSetup.acceptAgreementCommand):
                agreements = tlv
                agreementFrames = frames
                reply(packet, success)
            default:
                reply(packet, success)
            }
        }
    }
}

@MainActor
final class SetupSlicingTests: XCTestCase {
    // The encrypted Agreements message is longer than one slice: it has to go out in slices, not as one long frame
    func testAgreementsReachAWatchWithASmallSliceSize() async throws {
        let watch = SmallSliceWatch()
        let result = await watch.session.completeSetup(watchName: "Band", accountId: "")

        XCTAssertEqual(result.failed, [])
        XCTAssertEqual(result.sent.count, 2)        // the time and the agreements
        XCTAssertTrue(watch.frameSizes.allSatisfy { $0 <= SmallSliceWatch.sliceSize }, "frames: \(watch.frameSizes)")
        XCTAssertEqual(watch.agreementFrames, 2)

        // The watch puts the slices together to the same message
        let list = try HuaweiTLV.parse(try XCTUnwrap(watch.agreements?.value(0x81)))
        let items = try list.items.map { try HuaweiTLV.parse($0.value) }
        XCTAssertEqual(items.map { String(decoding: $0.value(0x03) ?? [], as: UTF8.self) },
                       ["software_update_service_statement", "device_information_management", "user_license_agreement"])
    }
}
