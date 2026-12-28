#if os(iOS)
import Network

/// Knows whether the device is on a cellular network.
@MainActor
public final class NetworkMonitor {
    private let monitor = NWPathMonitor()

    public init() {
        monitor.start(queue: .global(qos: .utility))
    }

    deinit { monitor.cancel() }

    public var isCellular: Bool {
        let path = monitor.currentPath
        // A VPN can hide what it runs on, but not that it is expensive.
        return path.usesInterfaceType(.cellular) || (path.usesInterfaceType(.other) && path.isExpensive)
    }
}
#endif
