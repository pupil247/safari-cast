import XCTest
@testable import CastKit

final class ProtobufTests: XCTestCase {
    func testVarintEncoding() {
        var d = Data()
        Protobuf.appendVarint(1, to: &d)
        XCTAssertEqual([UInt8](d), [0x01])
        d = Data()
        Protobuf.appendVarint(300, to: &d)
        XCTAssertEqual([UInt8](d), [0xAC, 0x02])
        d = Data()
        Protobuf.appendVarint(UInt64.max, to: &d)
        XCTAssertEqual(d.count, 10)
        var r = Protobuf.Reader(data: d)
        XCTAssertEqual(try r.readVarint(), UInt64.max)
    }

    func testKnownEncodingOfConnectMessage() throws {
        let m = CastMessage(sourceId: "sender-0", destinationId: "receiver-0",
                            namespace: "urn:x-cast:com.google.cast.tp.connection",
                            payloadUTF8: #"{"type":"CONNECT"}"#)
        let bytes = [UInt8](m.encoded())
        // field 1 varint 0
        XCTAssertEqual(Array(bytes[0..<2]), [0x08, 0x00])
        // field 2 length-delimited "sender-0"
        XCTAssertEqual(bytes[2], 0x12)
        XCTAssertEqual(bytes[3], 8)
        XCTAssertEqual(String(bytes: bytes[4..<12], encoding: .utf8), "sender-0")
        // field 3 "receiver-0"
        XCTAssertEqual(bytes[12], 0x1A)
        XCTAssertEqual(bytes[13], 10)
        // field 4 namespace (40 bytes)
        XCTAssertEqual(bytes[24], 0x22)
        XCTAssertEqual(Int(bytes[25]), "urn:x-cast:com.google.cast.tp.connection".utf8.count)
        // field 5 varint 0 then field 6
        let afterNs = 26 + Int(bytes[25])
        XCTAssertEqual(Array(bytes[afterNs..<(afterNs + 2)]), [0x28, 0x00])
        XCTAssertEqual(bytes[afterNs + 2], 0x32)
    }

    func testRoundTripString() throws {
        let m = CastMessage(sourceId: "a", destinationId: "b", namespace: CastProtocol.Namespace.media,
                            json: ["type": "PLAY", "mediaSessionId": 3, "requestId": 7])
        let decoded = try CastMessage(decoding: m.encoded())
        XCTAssertEqual(decoded, m)
        XCTAssertEqual(decoded.jsonPayload?["type"] as? String, "PLAY")
        XCTAssertEqual(CastProtocol.requestId(of: decoded.jsonPayload!), 7)
    }

    func testRoundTripBinaryAndLongPayload() throws {
        let big = Data((0..<5000).map { UInt8($0 % 251) })
        let m = CastMessage(sourceId: "s", destinationId: "d", namespace: "ns", payloadBinary: big)
        let decoded = try CastMessage(decoding: m.encoded())
        XCTAssertEqual(decoded.payloadType, .binary)
        XCTAssertEqual(decoded.payloadBinary, big)
    }

    func testDecodeSkipsUnknownFields() throws {
        var d = CastMessage(sourceId: "s", destinationId: "d", namespace: "ns", payloadUTF8: "{}").encoded()
        Protobuf.appendVarintField(15, 42, to: &d)          // unknown varint
        Protobuf.appendBytesField(16, Data([1, 2, 3]), to: &d) // unknown bytes
        d.append(contentsOf: [0x8D, 0x01, 1, 2, 3, 4])      // field 17 fixed32
        let decoded = try CastMessage(decoding: d)
        XCTAssertEqual(decoded.payloadUTF8, "{}")
    }

    func testDecodeErrors() {
        XCTAssertThrowsError(try CastMessage(decoding: Data([0x12, 0x05, 0x61]))) { e in
            XCTAssertEqual(e as? ProtobufError, .truncated)
        }
        XCTAssertThrowsError(try CastMessage(decoding: Data([0x08, 0x00]))) { e in
            XCTAssertEqual(e as? ProtobufError, .missingRequiredField)
        }
    }
}

final class FramingTests: XCTestCase {
    func testFrameHasBigEndianLength() {
        let payload = Data(repeating: 7, count: 0x0102)
        let framed = CastFraming.frame(payload)
        XCTAssertEqual(Array(framed.prefix(4)), [0, 0, 1, 2])
        XCTAssertEqual(framed.count, 4 + 0x0102)
    }

    func testIncrementalDecoding() throws {
        let m1 = CastMessage(sourceId: "receiver-0", destinationId: "*", namespace: CastProtocol.Namespace.heartbeat,
                             json: CastProtocol.ping())
        let m2 = CastMessage(sourceId: "receiver-0", destinationId: "sender-0", namespace: CastProtocol.Namespace.receiver,
                             json: ["type": "RECEIVER_STATUS", "requestId": 1])
        let stream = CastFraming.frame(m1) + CastFraming.frame(m2)
        var decoder = CastFrameDecoder()
        var got: [CastMessage] = []
        // Feed one byte at a time.
        for b in stream {
            decoder.append(Data([b]))
            got += try decoder.nextMessages()
        }
        XCTAssertEqual(got, [m1, m2])
        XCTAssertEqual(decoder.bufferedByteCount, 0)
    }

    func testRejectsOversizedFrame() {
        var decoder = CastFrameDecoder()
        decoder.append(Data([0x7F, 0, 0, 0]))
        XCTAssertThrowsError(try decoder.nextFrame())
    }
}
