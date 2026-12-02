import Foundation
import Synchronization

/// 外部コマンド（ping など）をタイムアウト付きで実行する
public enum ProcessRunner {
    public struct Output: Sendable {
        public let exitStatus: Int32
        public let standardOutput: String
        /// タイムアウトで打ち切ったか
        public let timedOut: Bool
    }

    public enum RunError: Error, Sendable {
        /// コマンドが存在しない・実行できない
        case notFound(String)
        case launchFailed(String)
    }

    /// コマンドを実行して標準出力を返す
    /// - Note: 出力は終了後にまとめて読む。数十KBを超える出力を出すコマンドには使わない
    public static func run(_ executablePath: String, arguments: [String], timeout: Duration) async throws(RunError) -> Output {
        guard FileManager.default.isExecutableFile(atPath: executablePath) else {
            throw .notFound(executablePath)
        }

        let box = ProcessBox(path: executablePath, arguments: arguments)
        do {
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    box.start(timeout: timeout, continuation: continuation)
                }
            } onCancel: {
                box.terminate(asTimeout: false)
            }
        } catch let error as RunError {
            throw error
        } catch {
            throw .launchFailed(error.localizedDescription)
        }
    }
}

/// Process と Pipe を1か所に閉じ込める（どちらも Sendable ではないため）
private final class ProcessBox: @unchecked Sendable {
    private let process = Process()
    private let pipe = Pipe()
    private let timedOut = Mutex(false)

    init(path: String, arguments: [String]) {
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
    }

    func start(timeout: Duration, continuation: CheckedContinuation<ProcessRunner.Output, any Error>) {
        process.terminationHandler = { [self] process in
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            continuation.resume(returning: ProcessRunner.Output(
                exitStatus: process.terminationStatus,
                standardOutput: String(decoding: data, as: UTF8.self),
                timedOut: self.timedOut.withLock { $0 }
            ))
            // 循環参照を切る
            process.terminationHandler = nil
        }
        do {
            try process.run()
        } catch {
            process.terminationHandler = nil
            continuation.resume(throwing: ProcessRunner.RunError.launchFailed(error.localizedDescription))
            return
        }
        let seconds = Double(timeout.components.seconds) + Double(timeout.components.attoseconds) / 1e18
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { [self] in
            terminate(asTimeout: true)
        }
    }

    func terminate(asTimeout: Bool) {
        guard process.isRunning else { return }
        if asTimeout { timedOut.withLock { $0 = true } }
        process.terminate()
    }
}
