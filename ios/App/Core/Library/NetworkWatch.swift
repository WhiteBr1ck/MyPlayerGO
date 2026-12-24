import Foundation
import Network

/// Tells the backend when the phone is in another network: connections from
/// before are dead, and a read on one would hang.
final class NetworkWatch {
    static let shared = NetworkWatch()
    private var monitor: NWPathMonitor?
    private var last: String?

    func start() {
        guard monitor == nil else { return }
        let m = NWPathMonitor()
        m.pathUpdateHandler = { path in
            // The one in use: another that comes or goes beside it (cellular
            // next to Wi-Fi) cuts nothing.
            let mark = path.status == .satisfied ? (path.availableInterfaces.first?.name ?? "") + " \(path.gateways)" : ""
            MainActor.assumeIsolated { NetworkWatch.shared.changed(to: mark) }
        }
        m.start(queue: .main)
        monitor = m
    }

    private func changed(to mark: String) {
        guard mark != last else { return }
        let isFirst = last == nil
        last = mark
        if !isFirst, !mark.isEmpty { Task { try? await Backend.shared.hostNetworkChanged() } }
    }
}
