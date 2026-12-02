import Foundation
import NetPulseCore

/// HTTPS の到達確認とグローバルIPの取得
public enum HTTPClient {
    /// HEAD リクエストを送り、応答があるまでの時間を測る（リダイレクトは追わない）
    public static func probe(_ site: HTTPSSite, timeout: TimeInterval = 5) async -> HTTPSOutcome {
        var request = URLRequest(url: site.url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
        request.httpMethod = "HEAD"

        // 毎回新しいセッション：前回の接続を使い回さず、名前解決・TCP・TLS から測る
        let session = makeSession(timeout: timeout)
        defer { session.invalidateAndCancel() }

        let clock = ContinuousClock()
        let start = clock.now
        do {
            let (_, response) = try await session.data(for: request)
            let elapsed = start.duration(to: clock.now)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            return HTTPSOutcome(site: site, result: .success(milliseconds: elapsed.milliseconds, statusCode: status))
        } catch {
            return HTTPSOutcome(site: site, result: .failure(reason: describe(error)))
        }
    }

    /// Cloudflare の trace からグローバルIPを取得する
    public static func globalIP(from url: URL, timeout: TimeInterval = 5) async -> String? {
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
        let session = makeSession(timeout: timeout)
        defer { session.invalidateAndCancel() }
        do {
            let (data, response) = try await session.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return CloudflareTraceParser.ipAddress(from: String(decoding: data, as: UTF8.self))
        } catch {
            return nil
        }
    }

    /// キャプティブポータル（ホテルなどのログイン画面）で止まっていないかを調べる
    public static func captivePortal(timeout: TimeInterval = 5) async -> CaptivePortalResult {
        let request = URLRequest(url: CheckTargets.captivePortalURL, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
        let session = makeSession(timeout: timeout)
        defer { session.invalidateAndCancel() }
        do {
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            return CaptivePortalResult.evaluate(statusCode: status, body: String(decoding: data.prefix(4096), as: UTF8.self))
        } catch {
            return .unavailable(reason: describe(error))
        }
    }

    private static func makeSession(timeout: TimeInterval) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration, delegate: NoRedirectDelegate.shared, delegateQueue: nil)
    }

    private static func describe(_ error: any Error) -> String {
        guard let urlError = error as? URLError else { return "接続失敗" }
        switch urlError.code {
        case .timedOut: return "タイムアウト"
        case .cannotFindHost, .dnsLookupFailed: return "名前解決できない"
        case .cannotConnectToHost: return "接続できない"
        case .notConnectedToInternet, .networkConnectionLost: return "ネットワークなし"
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
             .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot, .clientCertificateRejected:
            return "TLSエラー"
        default: return "接続失敗"
        }
    }
}

/// リダイレクトを追わない（問い合わせ先一覧に無いホストへ接続しないため）
private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    static let shared = NoRedirectDelegate()

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? {
        nil
    }
}
