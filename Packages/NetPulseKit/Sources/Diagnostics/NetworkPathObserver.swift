import Network

/// ネットワーク経路の状態（NWPathMonitor の結果を、アプリで使う形にしたもの）
public struct NetworkPathSnapshot: Equatable, Sendable {
    public enum ConnectionType: Sendable {
        case wifi
        case wired
        case other
        case none
    }

    public let isConnected: Bool
    /// Wi-Fi / 有線のうち、OSが優先して使っているインターフェース名（VPNのutunなどは除く）
    public let primaryInterfaceName: String?
    public let connectionType: ConnectionType

    public init(isConnected: Bool, primaryInterfaceName: String?, connectionType: ConnectionType) {
        self.isConnected = isConnected
        self.primaryInterfaceName = primaryInterfaceName
        self.connectionType = connectionType
    }
}

/// ネットワークの変化を監視する
public enum NetworkPathObserver {
    /// ネットワークが変わるたびに状態を流す
    public static func updates() -> AsyncStream<NetworkPathSnapshot> {
        AsyncStream { continuation in
            let task = Task {
                for await path in NWPathMonitor() {
                    continuation.yield(snapshot(from: path))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    static func snapshot(from path: NWPath) -> NetworkPathSnapshot {
        // availableInterfaces はOSの優先順。物理インターフェース（Wi-Fi / 有線）の先頭を使う
        let physical = path.availableInterfaces.first { $0.type == .wifi || $0.type == .wiredEthernet }
        let type: NetworkPathSnapshot.ConnectionType
        switch physical?.type {
        case .wifi: type = .wifi
        case .wiredEthernet: type = .wired
        default: type = path.status == .satisfied ? .other : .none
        }
        return NetworkPathSnapshot(
            isConnected: path.status == .satisfied,
            primaryInterfaceName: physical?.name,
            connectionType: type
        )
    }
}
