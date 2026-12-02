import Foundation
import Network
import NetPulseCore
import Synchronization

/// DNS サーバーに UDP で直接問い合わせる（OS のリゾルバーを通さない）
public enum DNSClient {
    public static func query(server: String, name: String, timeout: Duration = .seconds(2)) async -> DNSOutcome.Result {
        let id = UInt16.random(in: .min ... .max)
        guard let packet = DNSMessage.makeQuery(id: id, name: name) else {
            return .failure(reason: "名前が不正")
        }

        let clock = ContinuousClock()
        let start = clock.now
        let result = await exchange(server: server, packet: packet, timeout: timeout)
        let elapsed = start.duration(to: clock.now)

        switch result {
        case let .success(data):
            do {
                let response = try DNSMessage.parseResponse(data, expectedID: id)
                guard response.responseCode == .noError else {
                    return .failure(reason: describe(response.responseCode))
                }
                guard !response.ipv4Addresses.isEmpty else {
                    return .failure(reason: "アドレスなし")
                }
                return .success(milliseconds: elapsed.milliseconds, addresses: response.ipv4Addresses)
            } catch {
                return .failure(reason: "応答が不正")
            }
        case let .failure(reason):
            return .failure(reason: reason)
        case .localNetworkDenied:
            return .unavailable(reason: "ローカルネットワークの許可が必要")
        }
    }

    private enum ExchangeResult: Sendable {
        case success(Data)
        case failure(String)
        /// macOS の「ローカルネットワーク」の許可が無いため、LAN内のDNSに送れない
        case localNetworkDenied
    }

    /// 1回だけ送って1回だけ受け取る
    private static func exchange(server: String, packet: Data, timeout: Duration) async -> ExchangeResult {
        let connection = NWConnection(host: NWEndpoint.Host(server), port: 53, using: .udp)
        let queue = DispatchQueue(label: "com.toarupc.NetPulse.dns")
        defer { connection.cancel() }

        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<ExchangeResult, Never>) in
                let once = ResumeOnce(continuation)
                connection.stateUpdateHandler = { state in
                    switch state {
                    case .ready:
                        connection.send(content: packet, completion: .contentProcessed { error in
                            if error != nil { once.resume(.failure("送信失敗")) }
                        })
                        connection.receiveMessage { data, _, _, error in
                            if let data, !data.isEmpty {
                                once.resume(.success(data))
                            } else {
                                once.resume(.failure(error == nil ? "応答なし" : "受信失敗"))
                            }
                        }
                    case .waiting, .failed:
                        if connection.currentPath?.unsatisfiedReason == .localNetworkDenied {
                            once.resume(.localNetworkDenied)
                        } else {
                            once.resume(.failure("接続できません"))
                        }
                    case .cancelled:
                        once.resume(.failure("中断"))
                    default:
                        break
                    }
                }
                connection.start(queue: queue)
                queue.asyncAfter(deadline: .now() + timeout.seconds) {
                    once.resume(.failure("タイムアウト"))
                }
            }
        } onCancel: {
            connection.cancel()
        }
    }

    private static func describe(_ code: DNSMessage.ResponseCode) -> String {
        switch code {
        case .noError: "成功"
        case .formatError: "形式エラー"
        case .serverFailure: "サーバーエラー"
        case .nameError: "名前が存在しない"
        case .notImplemented: "未対応"
        case .refused: "拒否"
        case let .other(value): "エラー \(value)"
        }
    }
}

/// continuation を1回だけ再開する
final class ResumeOnce<T: Sendable>: Sendable {
    private let continuation: Mutex<CheckedContinuation<T, Never>?>

    init(_ continuation: CheckedContinuation<T, Never>) {
        self.continuation = Mutex(continuation)
    }

    func resume(_ value: T) {
        let pending = continuation.withLock { stored -> CheckedContinuation<T, Never>? in
            defer { stored = nil }
            return stored
        }
        pending?.resume(returning: value)
    }
}

extension Duration {
    /// ミリ秒（小数）
    var milliseconds: Double {
        Double(components.seconds) * 1000 + Double(components.attoseconds) / 1e15
    }

    /// 秒（小数）
    var seconds: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}
