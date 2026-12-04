import Foundation

/// A URLSessionDelegate that permits self-signed TLS certificates ONLY for a specific configured host.
public final class SelfSignedTLSDelegate: NSObject, URLSessionDelegate, Sendable {
    public let allowedHost: String?
    public let allowSelfSigned: Bool

    public init(allowedHost: String?, allowSelfSigned: Bool) {
        self.allowedHost = allowedHost?.lowercased()
        self.allowSelfSigned = allowSelfSigned
    }

    public func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard allowSelfSigned,
              challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let serverTrust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }

        if let allowedHost,
           challenge.protectionSpace.host.lowercased() != allowedHost {
            completionHandler(.performDefaultHandling, nil)
            return
        }

        completionHandler(.useCredential, URLCredential(trust: serverTrust))
    }
}
