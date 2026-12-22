//
//  AccountDeletionRefreshTests.swift
//  BodegasNYCTests
//
//  Delete Account when the access token has expired, so the SDK refreshes
//  the session before the function is called (#287): what the user reads,
//  whether they stay signed in, and what is reported, for each way the
//  refresh can end. A stub that answers by path stands in for GoTrue's /token
//  and /logout and for the delete-account function; the SDK between is real.
//

import Auth
import Foundation
import Testing

@testable import BodegasNYC

extension NetworkingTests {

@Suite
@MainActor
struct AccountDeletionRefreshTests {
    private struct Result {
        let state: AccountViewModel.DeletionState
        /// Whether the SDK still holds a session on this device.
        let keepsSession: Bool
        let reports: [TelemetryErrorReport]
        /// The bearer of each request that reached the delete-account function.
        let deleteBearers: [String?]
        /// The bearer of each /logout, sent once the local session is dropped.
        let logoutBearers: [String?]
    }

    /// What the token endpoint does with every refresh.
    private enum Refresh {
        case answer(status: Int, headers: [String: String] = versioned, body: Data)
        case fail(URLError.Code)
    }

    /// The version header GoTrue echoes with a `{code, message}` error body.
    nonisolated private static let versioned = [
        "Content-Type": "application/json", "X-Supabase-Api-Version": "2024-01-01"
    ]
    nonisolated private static let unversioned = ["Content-Type": "application/json"]

    /// Deletes with an expired access token. Requests are answered by path,
    /// not from a queue: `SessionStore` starts a refresh of its own, and the
    /// SDK retries some failures, so how many refreshes are sent, and when,
    /// must not matter. The function and /logout answer 204 if asked.
    private func deleteAfterRefresh(_ refresh: Refresh) async throws -> Result {
        let bearers = Captured<[String: [String?]]>([:])
        let fetch: AccountService.Fetch = { request in
            let url = try #require(request.url)
            let answer: (status: Int, headers: [String: String], body: Data)
            switch (url.lastPathComponent, refresh) {
            case ("token", .fail(let code)):
                throw URLError(code)
            case ("token", .answer(let status, let headers, let body)):
                answer = (status, headers, body)
            case ("delete-account", _), ("logout", _):
                var log = bearers.get()
                log[url.lastPathComponent, default: []].append(request.value(forHTTPHeaderField: "Authorization"))
                bearers.set(log)
                answer = (204, [:], Data())
            default:
                Issue.record("unexpected request to \(url)")
                throw URLError(.unsupportedURL)
            }
            let response = try #require(HTTPURLResponse(
                url: url, statusCode: answer.status, httpVersion: "HTTP/1.1", headerFields: answer.headers
            ))
            return (answer.body, response)
        }

        let storage = InMemoryAuthLocalStorage()
        try storage.store(
            key: "supabase.auth.token", value: JSONEncoder().encode(makeTestSession(expiresIn: -3600))
        )
        let auth = AuthClient(configuration: AuthClient.Configuration(
            url: URL(string: "https://example.supabase.co/auth/v1")!,
            headers: ["apikey": "test-anon-key"],
            localStorage: storage,
            logger: nil,
            fetch: fetch,
            emitLocalSessionAsInitialSession: true // as `SupabaseEnvironment` does
        ))
        let service = AccountService(
            auth: auth,
            functionsURL: URL(string: "https://example.supabase.co/functions/v1")!,
            anonKey: "test-anon-key",
            fetch: fetch
        )
        let (telemetry, sink) = makeRecordingTelemetry()
        let viewModel = AccountViewModel(
            accountService: service, sessionStore: SessionStore(auth: auth), telemetry: telemetry
        )

        viewModel.confirmRequested()
        viewModel.proceed()
        await viewModel.waitForPendingDeleteForTesting()
        return Result(
            state: viewModel.state,
            keepsSession: auth.currentSession != nil,
            reports: sink.reports,
            deleteBearers: bearers.get()["delete-account"] ?? [],
            logoutBearers: bearers.get()["logout"] ?? []
        )
    }

    private func report(_ code: String?) -> TelemetryErrorReport {
        TelemetryErrorReport(context: "account.delete", errorType: "BodegasNYC.AccountService.Error", code: code)
    }

    /// protects=#287: a session refresh the auth server refuses ends on
    /// "Sign in again, then delete.", never reaches the delete-account
    /// function, and still sends one report, with Auth's code when the SDK
    /// passes one on. The SDK itself drops the session for the codes that
    /// mean it is over; for the others the user stays signed in;
    /// fails_when=a refusal reads as "Couldn't reach the server", deletes
    /// anyway, signs out a user the SDK kept, or loses its code;
    /// no_claim=that the hosted auth server sends these bodies (they follow
    /// supabase/auth's source, not a recorded answer).
    @Test func aRefusedRefreshSaysSignInAgain() async throws {
        let refusals: [(status: Int, headers: [String: String], body: String, keepsSession: Bool, code: String?)] = [
            (400, Self.versioned, #"{"code":"refresh_token_not_found","message":"x"}"#, false, nil),
            (400, Self.versioned, #"{"code":"session_expired","message":"x"}"#, false, nil),
            (400, Self.versioned, #"{"code":"user_banned","message":"x"}"#, true, "user_banned"),
            (400, Self.versioned, #"{"code":"validation_failed","message":"x"}"#, true, "validation_failed"),
            (401, Self.versioned, #"{"code":"bad_jwt","message":"x"}"#, true, "bad_jwt"),
            // The OAuth shape: decodable, but the SDK finds no code in it.
            (400, Self.unversioned,
             #"{"error":"invalid_grant","error_description":"x"}"#, true, "unknown")
        ]
        for refusal in refusals {
            let result = try await deleteAfterRefresh(
                .answer(status: refusal.status, headers: refusal.headers, body: Data(refusal.body.utf8))
            )
            #expect(result.state == .failed(.signInAgain), "\(refusal.body)")
            #expect(result.keepsSession == refusal.keepsSession, "\(refusal.body)")
            #expect(result.reports == [report(refusal.code)], "\(refusal.body)")
            #expect(result.deleteBearers.isEmpty, "\(refusal.body)")
        }
    }

    /// protects=#287: a refresh that failed without the server judging the
    /// session keeps the unreachable line and the session: offline (no
    /// report, #276), a timeout, a rate limit, too many refreshes at once, a
    /// server error, a 401 or 403 with no Auth code in it (a gateway or a
    /// captive portal), and a 400 whose body the SDK can't decode (a proxy's
    /// HTML, or GoTrue's pre-2024 body with its numeric `code`, which the
    /// SDK's version header rules out);
    /// fails_when=any of them tells the user to sign in again, drops the
    /// session, deletes anyway, or an offline refresh sends a report;
    /// no_claim=which codes a real outage produces on device.
    @Test func aRefreshThatWasNotRefusedStaysUnreachable() async throws {
        for (code, reported) in [(URLError.Code.notConnectedToInternet, false), (.timedOut, true)] {
            let result = try await deleteAfterRefresh(.fail(code))
            #expect(result.state == .failed(.unreachable), "\(code)")
            #expect(result.keepsSession, "\(code)")
            #expect(result.reports == (reported ? [report(String(code.rawValue))] : []), "\(code)")
            #expect(result.deleteBearers.isEmpty, "\(code)")
        }

        let answers: [(status: Int, body: String, code: String)] = [
            (429, #"{"code":"over_request_rate_limit","message":"x"}"#, "over_request_rate_limit"),
            (409, #"{"code":"conflict","message":"x"}"#, "conflict"),
            (500, #"{"code":"unexpected_failure","message":"x"}"#, "unexpected_failure"),
            (401, #"{"message":"Invalid API key"}"#, "unknown"),
            (403, "<html>", "unexpected_failure"),
            (400, "<html>", "unexpected_failure"),
            (400, #"{"code":400,"error_code":"refresh_token_not_found","msg":"x"}"#, "unexpected_failure")
        ]
        for answer in answers {
            let result = try await deleteAfterRefresh(.answer(status: answer.status, body: Data(answer.body.utf8)))
            #expect(result.state == .failed(.unreachable), "\(answer.status) \(answer.body)")
            #expect(result.keepsSession, "\(answer.status) \(answer.body)")
            #expect(result.reports == [report(answer.code)], "\(answer.status) \(answer.body)")
            #expect(result.deleteBearers.isEmpty, "\(answer.status) \(answer.body)")
        }
    }

    /// protects=#287: a refresh that works is invisible: the delete goes out
    /// with the new access token, ends on `.deleted`, signs out and sends no
    /// report;
    /// fails_when=the refresh leg blocks a good session, or the expired
    /// token is sent;
    /// no_claim=the hosted token endpoint's own answer.
    @Test func aRefreshThatWorksGoesOnToDelete() async throws {
        let fresh = makeTestSession(accessToken: "fresh-access-token")
        let result = try await deleteAfterRefresh(
            .answer(status: 200, body: AuthClient.Configuration.jsonEncoder.encode(fresh))
        )
        #expect(result.state == .deleted(.deleted))
        #expect(result.reports.isEmpty)
        #expect(result.deleteBearers == ["Bearer fresh-access-token"])
        // Not `keepsSession`: a refresh `SessionStore` started may land after
        // the sign-out. AccountViewModelTests covers the cleared session.
        #expect(result.logoutBearers == ["Bearer fresh-access-token"])
    }
}

}
