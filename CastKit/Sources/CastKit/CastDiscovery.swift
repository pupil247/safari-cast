#if canImport(Network)
import Foundation
import Network

/// Finds Chromecasts on the local network via Bonjour (`_googlecast._tcp`).
public enum CastDiscovery {
    public static func discover(timeout: TimeInterval = 3) async throws -> [CastDevice] {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<[CastDevice], Error>) in
            let queue = DispatchQueue(label: "CastKit.CastDiscovery")
            let browser = NWBrowser(for: .bonjourWithTXTRecord(type: CastProtocol.serviceType, domain: nil),
                                    using: .tcp)
            let devices = LockedBox<[String: CastDevice]>([:])
            let lastError = LockedBox<NWError?>(nil)
            let done = LockedBox(false)

            browser.browseResultsChangedHandler = { results, _ in
                for result in results {
                    guard case let .service(name, _, _, _) = result.endpoint else { continue }
                    var friendly = name
                    var model: String?
                    if case let .bonjour(txt) = result.metadata {
                        if let fn = txt["fn"], !fn.isEmpty { friendly = fn }
                        model = txt["md"]
                    }
                    devices.value[name] = CastDevice(id: name, name: friendly, model: model)
                }
            }
            browser.stateUpdateHandler = { state in
                switch state {
                case .failed(let e), .waiting(let e): lastError.value = e
                default: break
                }
            }
            browser.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) {
                guard !done.value else { return }
                done.value = true
                browser.cancel()
                let list = devices.value.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
                if list.isEmpty, let error = lastError.value {
                    cont.resume(throwing: CastError.discoveryFailed(describe(error)))
                } else {
                    cont.resume(returning: list)
                }
            }
        }
    }

    static func describe(_ error: NWError) -> String {
        if case let .dns(code) = error, code == -65570 {
            return "accès au réseau local refusé (Réglages Système > Confidentialité et sécurité > Réseau local)"
        }
        return error.localizedDescription
    }

    public static func endpoint(forDeviceId id: String) -> NWEndpoint {
        if let manual = CastDevice.manualAddress(fromId: id) {
            return .hostPort(host: NWEndpoint.Host(manual.host),
                             port: NWEndpoint.Port(rawValue: manual.port) ?? 8009)
        }
        return .service(name: id, type: CastProtocol.serviceType, domain: "local.", interface: nil)
    }
}
#endif
