import Auth
import Foundation

/// Calls the `delete-account` edge function (#127, spec item 3) as one
/// `URLRequest`, with the user's access token as the bearer. The function
/// revokes Sign in with Apple (when the user has an Apple identity), deletes
/// the auth user and sweeps their photos out of Storage; see
/// `supabase/functions/delete-account/lib.ts` for the contract.
///
/// Signing out locally afterwards is the caller's job (`AccountViewModel`).
nonisolated struct AccountService: Sendable {
    typealias Fetch = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    /// What a successful call means for the terminal line (design DS6).
    enum Outcome: Equatable, Sendable {
        /// 204: the account is gone and so are its photos.
        case deleted
        /// 202 `cleanup_pending`: the account is gone; the photo sweep
        /// failed twice and some objects remain for now.
        case deletedCleanupPending
    }

    nonisolated enum Error: Swift.Error, Equatable, Sendable {
        /// No session to send: the user is not signed in on this device, or
        /// the SDK just dropped a session the auth server says is over
        /// (`refresh_token_not_found`, `session_expired` and the like).
        case notSignedIn
        /// The auth server refused to refresh the session, so the function
        /// was never called, but the SDK kept the session (#287): a banned
        /// user, a malformed refresh token, or an OAuth `invalid_grant` body.
        /// Retrying can't help; signing in again is the way forward. Keeps
        /// the error for `Telemetry`'s code.
        case refreshRefused(AuthError)
        /// The function answered something other than 204/202. `code` is the
        /// body's stable `code` when it parsed, else `nil`; callers map by
        /// `code` first and fall back to `status`.
        case server(status: Int, code: String?, message: String?)
        /// The request never got an HTTP answer (or the session refresh
        /// failed on the way without being refused). The error is the one
        /// caught, as thrown (URLSession's `URLError`, or the refresh's), so
        /// `Telemetry` can drop an offline phone and report the code (#276);
        /// `nil` when an answer came back that was not HTTP.
        case transport((any Swift.Error)?)

        /// Two transport failures are equal when their errors have the same
        /// domain and code: a `URLError` from URLSession carries `userInfo`
        /// (the failing URL) that a test's own `URLError(code)` does not.
        static func == (lhs: Self, rhs: Self) -> Bool {
            switch (lhs, rhs) {
            case (.notSignedIn, .notSignedIn):
                true
            case let (.refreshRefused(lhsError), .refreshRefused(rhsError)):
                lhsError == rhsError
            case let (.server(lhsStatus, lhsCode, lhsMessage), .server(rhsStatus, rhsCode, rhsMessage)):
                lhsStatus == rhsStatus && lhsCode == rhsCode && lhsMessage == rhsMessage
            case let (.transport(lhsError), .transport(rhsError)):
                sameFailure(lhsError, rhsError)
            case (.notSignedIn, _), (.refreshRefused, _), (.server, _), (.transport, _):
                false
            }
        }

        private static func sameFailure(_ lhs: (any Swift.Error)?, _ rhs: (any Swift.Error)?) -> Bool {
            guard let lhs, let rhs else { return lhs == nil && rhs == nil }
            let (lhsError, rhsError) = (lhs as NSError, rhs as NSError)
            return lhsError.domain == rhsError.domain && lhsError.code == rhsError.code
        }
    }

    private let auth: AuthClient
    private let functionsURL: URL
    private let anonKey: String
    private let fetch: Fetch

    init(auth: AuthClient, functionsURL: URL, anonKey: String, fetch: @escaping Fetch) {
        self.auth = auth
        self.functionsURL = functionsURL
        self.anonKey = anonKey
        self.fetch = fetch
    }

    var deleteAccountURL: URL { functionsURL.appendingPathComponent("delete-account") }

    /// POSTs `{"appleAuthorizationCode": <code or null>}`. `auth.session`
    /// refreshes an expired access token first.
    func deleteAccount(appleAuthorizationCode: String?) async throws(Error) -> Outcome {
        let session: Session
        do {
            session = try await auth.session
        } catch AuthError.sessionMissing {
            throw .notSignedIn
        } catch let error as AuthError where Self.isRefusal(error) {
            throw .refreshRefused(error)
        } catch {
            throw .transport(error)
        }

        var request = URLRequest(url: deleteAccountURL)
        request.httpMethod = "POST"
        request.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // An explicit `null` when there is no code (a synthesized `Encodable`
        // would omit the key).
        let body: [String: Any] = ["appleAuthorizationCode": appleAuthorizationCode ?? NSNull()]
        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        } catch {
            throw .transport(error)
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await fetch(request)
        } catch {
            throw .transport(error)
        }
        guard let http = response as? HTTPURLResponse else {
            throw .transport(nil)
        }
        switch http.statusCode {
        case 204:
            return .deleted
        case 202:
            return .deletedCleanupPending
        default:
            let body = try? JSONDecoder().decode(ErrorBody.self, from: data)
            throw .server(status: http.statusCode, code: body?.code, message: body?.message)
        }
    }

    /// Whether the auth server judged the session and refused to refresh it,
    /// as opposed to failing to answer (#287). It refuses with a 400 and a
    /// body the SDK can decode; an undecodable one (`unexpectedFailure`, a
    /// proxy's HTML) came from something in front of the server. A 401 or
    /// 403 also needs an Auth code, since a gateway answers those in JSON
    /// without one (`unknown`). A rate limit (429), too many refreshes at
    /// once (409) and a 5xx say nothing about the session.
    private static func isRefusal(_ error: AuthError) -> Bool {
        guard case .api(_, let errorCode, _, let response) = error else { return false }
        switch response.statusCode {
        case 400: return errorCode != .unexpectedFailure
        case 401, 403: return errorCode != .unknown && errorCode != .unexpectedFailure
        default: return false
        }
    }

    private struct ErrorBody: Decodable {
        let code: String?
        let message: String?
    }
}
