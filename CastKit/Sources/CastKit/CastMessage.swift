import Foundation

/// Minimal hand-rolled protobuf encoding of the Cast v2 `CastMessage`:
///
/// ```proto
/// message CastMessage {
///   required ProtocolVersion protocol_version = 1; // CASTV2_1_0 = 0
///   required string source_id = 2;
///   required string destination_id = 3;
///   required string namespace = 4;
///   required PayloadType payload_type = 5;          // STRING = 0, BINARY = 1
///   optional string payload_utf8 = 6;
///   optional bytes payload_binary = 7;
/// }
/// ```
public struct CastMessage: Equatable {
    public enum PayloadType: UInt64 {
        case string = 0
        case binary = 1
    }

    public var protocolVersion: UInt64 = 0
    public var sourceId: String
    public var destinationId: String
    public var namespace: String
    public var payloadType: PayloadType
    public var payloadUTF8: String?
    public var payloadBinary: Data?

    public init(sourceId: String, destinationId: String, namespace: String, payloadUTF8: String) {
        self.sourceId = sourceId
        self.destinationId = destinationId
        self.namespace = namespace
        self.payloadType = .string
        self.payloadUTF8 = payloadUTF8
        self.payloadBinary = nil
    }

    public init(sourceId: String, destinationId: String, namespace: String, payloadBinary: Data) {
        self.sourceId = sourceId
        self.destinationId = destinationId
        self.namespace = namespace
        self.payloadType = .binary
        self.payloadUTF8 = nil
        self.payloadBinary = payloadBinary
    }

    /// Convenience: JSON payload message.
    public init(sourceId: String, destinationId: String, namespace: String, json: [String: Any]) {
        self.init(sourceId: sourceId, destinationId: destinationId, namespace: namespace,
                  payloadUTF8: CastJSON.encode(json))
    }

    /// The UTF-8 payload decoded as a JSON object, if possible.
    public var jsonPayload: [String: Any]? {
        guard let s = payloadUTF8 else { return nil }
        return CastJSON.decode(s)
    }

    // MARK: Encoding

    public func encoded() -> Data {
        var out = Data()
        Protobuf.appendVarintField(1, protocolVersion, to: &out)
        Protobuf.appendBytesField(2, Data(sourceId.utf8), to: &out)
        Protobuf.appendBytesField(3, Data(destinationId.utf8), to: &out)
        Protobuf.appendBytesField(4, Data(namespace.utf8), to: &out)
        Protobuf.appendVarintField(5, payloadType.rawValue, to: &out)
        if let s = payloadUTF8 {
            Protobuf.appendBytesField(6, Data(s.utf8), to: &out)
        }
        if let b = payloadBinary {
            Protobuf.appendBytesField(7, b, to: &out)
        }
        return out
    }

    // MARK: Decoding

    public init(decoding data: Data) throws {
        var reader = Protobuf.Reader(data: data)
        var version: UInt64 = 0
        var source: String?
        var destination: String?
        var ns: String?
        var type: PayloadType = .string
        var utf8: String?
        var binary: Data?

        while !reader.isAtEnd {
            let (field, wireType) = try reader.readTag()
            switch (field, wireType) {
            case (1, .varint): version = try reader.readVarint()
            case (2, .lengthDelimited): source = try reader.readString()
            case (3, .lengthDelimited): destination = try reader.readString()
            case (4, .lengthDelimited): ns = try reader.readString()
            case (5, .varint):
                let raw = try reader.readVarint()
                guard let t = PayloadType(rawValue: raw) else { throw ProtobufError.invalidValue }
                type = t
            case (6, .lengthDelimited): utf8 = try reader.readString()
            case (7, .lengthDelimited): binary = try reader.readBytes()
            default: try reader.skip(wireType)
            }
        }
        guard let source, let destination, let ns else { throw ProtobufError.missingRequiredField }
        self.protocolVersion = version
        self.sourceId = source
        self.destinationId = destination
        self.namespace = ns
        self.payloadType = type
        self.payloadUTF8 = utf8
        self.payloadBinary = binary
    }
}

public enum ProtobufError: Error, Equatable {
    case truncated
    case varintTooLong
    case invalidUTF8
    case invalidValue
    case unsupportedWireType(UInt64)
    case missingRequiredField
}

enum Protobuf {
    enum WireType: UInt64 {
        case varint = 0
        case fixed64 = 1
        case lengthDelimited = 2
        case fixed32 = 5
    }

    static func appendVarint(_ value: UInt64, to out: inout Data) {
        var v = value
        while v >= 0x80 {
            out.append(UInt8(v & 0x7F) | 0x80)
            v >>= 7
        }
        out.append(UInt8(v))
    }

    static func appendTag(_ field: UInt64, _ wire: WireType, to out: inout Data) {
        appendVarint((field << 3) | wire.rawValue, to: &out)
    }

    static func appendVarintField(_ field: UInt64, _ value: UInt64, to out: inout Data) {
        appendTag(field, .varint, to: &out)
        appendVarint(value, to: &out)
    }

    static func appendBytesField(_ field: UInt64, _ bytes: Data, to out: inout Data) {
        appendTag(field, .lengthDelimited, to: &out)
        appendVarint(UInt64(bytes.count), to: &out)
        out.append(bytes)
    }

    struct Reader {
        let bytes: [UInt8]
        var index = 0

        init(data: Data) { self.bytes = [UInt8](data) }

        var isAtEnd: Bool { index >= bytes.count }

        mutating func readVarint() throws -> UInt64 {
            var result: UInt64 = 0
            var shift: UInt64 = 0
            while true {
                guard index < bytes.count else { throw ProtobufError.truncated }
                guard shift < 64 else { throw ProtobufError.varintTooLong }
                let b = bytes[index]
                index += 1
                result |= UInt64(b & 0x7F) << shift
                if b & 0x80 == 0 { return result }
                shift += 7
            }
        }

        mutating func readTag() throws -> (UInt64, WireType) {
            let key = try readVarint()
            let raw = key & 0x07
            guard let wire = WireType(rawValue: raw) else { throw ProtobufError.unsupportedWireType(raw) }
            return (key >> 3, wire)
        }

        mutating func readBytes() throws -> Data {
            let len = try readVarint()
            guard len <= UInt64(bytes.count - index) else { throw ProtobufError.truncated }
            let end = index + Int(len)
            let d = Data(bytes[index..<end])
            index = end
            return d
        }

        mutating func readString() throws -> String {
            let d = try readBytes()
            guard let s = String(data: d, encoding: .utf8) else { throw ProtobufError.invalidUTF8 }
            return s
        }

        mutating func skip(_ wire: WireType) throws {
            switch wire {
            case .varint: _ = try readVarint()
            case .lengthDelimited: _ = try readBytes()
            case .fixed64:
                guard bytes.count - index >= 8 else { throw ProtobufError.truncated }
                index += 8
            case .fixed32:
                guard bytes.count - index >= 4 else { throw ProtobufError.truncated }
                index += 4
            }
        }
    }
}

/// JSON helpers for Cast payloads (stable key order makes tests deterministic).
public enum CastJSON {
    public static func encode(_ object: [String: Any]) -> String {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              let s = String(data: data, encoding: .utf8) else { return "{}" }
        return s
    }

    public static func decode(_ string: String) -> [String: Any]? {
        guard let data = string.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data),
              let dict = obj as? [String: Any] else { return nil }
        return dict
    }
}
