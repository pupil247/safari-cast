import Foundation

/// Cast v2 wire framing: each `CastMessage` is preceded by its length as a
/// 4-byte big-endian unsigned integer.
public enum CastFraming {
    /// Maximum message size accepted (the Cast spec caps messages at 64 KiB).
    public static let maxMessageSize = 64 * 1024

    public static func frame(_ message: CastMessage) -> Data {
        frame(message.encoded())
    }

    public static func frame(_ payload: Data) -> Data {
        var out = Data(capacity: payload.count + 4)
        let len = UInt32(payload.count)
        out.append(UInt8((len >> 24) & 0xFF))
        out.append(UInt8((len >> 16) & 0xFF))
        out.append(UInt8((len >> 8) & 0xFF))
        out.append(UInt8(len & 0xFF))
        out.append(payload)
        return out
    }
}

public enum CastFramingError: Error, Equatable {
    case messageTooLarge(Int)
}

/// Incremental decoder: feed it bytes as they arrive from the socket and pull
/// out complete messages.
public struct CastFrameDecoder {
    private var buffer: [UInt8] = []

    public init() {}

    public var bufferedByteCount: Int { buffer.count }

    public mutating func append(_ data: Data) {
        buffer.append(contentsOf: data)
    }

    /// Returns the next complete frame payload, or nil if more bytes are needed.
    public mutating func nextFrame() throws -> Data? {
        guard buffer.count >= 4 else { return nil }
        let len = Int(buffer[0]) << 24 | Int(buffer[1]) << 16 | Int(buffer[2]) << 8 | Int(buffer[3])
        guard len <= CastFraming.maxMessageSize else { throw CastFramingError.messageTooLarge(len) }
        guard buffer.count >= 4 + len else { return nil }
        let payload = Data(buffer[4..<(4 + len)])
        buffer.removeFirst(4 + len)
        return payload
    }

    /// Decodes every complete message currently buffered.
    public mutating func nextMessages() throws -> [CastMessage] {
        var out: [CastMessage] = []
        while let frame = try nextFrame() {
            out.append(try CastMessage(decoding: frame))
        }
        return out
    }
}
