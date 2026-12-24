import Foundation
import Network
import Observation

/// Servers that announce themselves in the local network (Bonjour).
@Observable
final class NetworkDiscovery {
    struct Found: Identifiable, Hashable {
        var name: String
        var `protocol`: String
        var scheme: String
        fileprivate var endpoint: NWEndpoint
        var id: String { "\(`protocol`)|\(name)" }
    }

    private(set) var servers: [Found] = []
    @ObservationIgnored private var browsers: [NWBrowser] = []
    @ObservationIgnored private var results: [String: [Found]] = [:]

    private static let kinds: [(type: String, proto: String, scheme: String)] = [
        ("_smb._tcp", "SMB", ""), ("_webdav._tcp", "WebDAV", "http"), ("_webdavs._tcp", "WebDAV", "https"),
        ("_nfs._tcp", "NFS", ""), ("_sftp-ssh._tcp", "SFTP", ""), ("_ftp._tcp", "FTP", "ftp"), ("_plexmediasvr._tcp", "Plex", "http"),
    ]

    func start() {
        guard browsers.isEmpty else { return }
        for k in Self.kinds {
            let b = NWBrowser(for: .bonjour(type: k.type, domain: nil), using: .tcp)
            b.browseResultsChangedHandler = { [weak self] found, _ in
                let list = found.compactMap { r -> Found? in
                    guard case .service(let name, _, _, _) = r.endpoint else { return nil }
                    return Found(name: name, protocol: k.proto, scheme: k.scheme, endpoint: r.endpoint)
                }
                MainActor.assumeIsolated {
                    self?.results[k.type] = list
                    self?.publish()
                }
            }
            b.start(queue: .main)
            browsers.append(b)
        }
    }

    func stop() {
        browsers.forEach { $0.cancel() }
        browsers = []
    }

    private func publish() {
        let all = Dictionary(results.values.joined().map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }).values
            .sorted { ($0.name, $0.protocol) < ($1.name, $1.protocol) }
        if all != servers { withMotion(.layout) { servers = all } }
    }

    /// The host and port behind an announcement.
    func resolve(_ f: Found) async -> (host: String, port: Int)? {
        await withCheckedContinuation { (done: CheckedContinuation<(host: String, port: Int)?, Never>) in
            let c = NWConnection(to: f.endpoint, using: .tcp)
            nonisolated(unsafe) var finished = false
            let finish: @Sendable ((host: String, port: Int)?) -> Void = { r in
                guard !finished else { return }
                finished = true
                c.cancel()
                done.resume(returning: r)
            }
            c.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    guard case .hostPort(let host, let port)? = c.currentPath?.remoteEndpoint else { return finish(nil) }
                    let text = switch host {
                    case .ipv4(let a): "\(a)"
                    case .ipv6(let a): "\(a)"
                    case .name(let n, _): n
                    @unknown default: ""
                    }
                    finish((text.split(separator: "%").first.map(String.init) ?? text, Int(port.rawValue)))
                case .failed, .cancelled: finish(nil)
                default: break
                }
            }
            c.start(queue: .main)
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { finish(nil) }
        }
    }
}
