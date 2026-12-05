import Foundation

public struct CastDevice: Equatable, Sendable {
    /// Stable id used by the extension: the Bonjour service name, or
    /// `ip:<host>[:port]` for a manually entered address.
    public var id: String
    public var name: String
    public var model: String?

    public init(id: String, name: String, model: String?) {
        self.id = id
        self.name = name
        self.model = model
    }

    public var dictionary: [String: Any] {
        var d: [String: Any] = ["id": id, "name": name]
        if let model { d["model"] = model }
        return d
    }

    /// Parses `ip:192.168.1.20` / `ip:192.168.1.20:8009` / `ip:[fe80::1]:8009`.
    public static func manualAddress(fromId id: String) -> (host: String, port: UInt16)? {
        guard id.hasPrefix("ip:") else { return nil }
        let rest = String(id.dropFirst(3)).trimmingCharacters(in: .whitespaces)
        guard !rest.isEmpty else { return nil }
        if rest.hasPrefix("[") {
            guard let close = rest.firstIndex(of: "]") else { return nil }
            let host = String(rest[rest.index(after: rest.startIndex)..<close])
            let after = rest[rest.index(after: close)...]
            if after.hasPrefix(":"), let p = UInt16(after.dropFirst()) { return (host, p) }
            return after.isEmpty ? (host, CastProtocol.defaultPort) : nil
        }
        let parts = rest.split(separator: ":", omittingEmptySubsequences: false)
        if parts.count == 2, let p = UInt16(parts[1]) { return (String(parts[0]), p) }
        if parts.count == 1 { return (rest, CastProtocol.defaultPort) }
        // Bare IPv6 without brackets.
        return (rest, CastProtocol.defaultPort)
    }
}
