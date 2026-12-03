import Foundation
import Network

final class ConnectivityMonitor {
    private let monitor = NWPathMonitor()
    init(onChange: @escaping @MainActor (PhotoAnalysisNetwork) -> Void) {
        monitor.pathUpdateHandler = { path in
            let connection: PhotoAnalysisNetwork
            if path.status != .satisfied { connection = .offline }
            else if path.usesInterfaceType(.cellular) || path.isExpensive { connection = .cellular }
            else if path.usesInterfaceType(.wifi) { connection = .wifi }
            else if path.usesInterfaceType(.wiredEthernet) { connection = .wired }
            else { connection = .other }
            Task { @MainActor in onChange(connection) }
        }
        monitor.start(queue: DispatchQueue(label: "photo-organize.connectivity"))
    }
    deinit { monitor.cancel() }
}
