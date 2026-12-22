//
//  AccountDeletionRefreshTests.swift
//  BodegasNYCTests
//
//  Delete Account when the access token has expired, so the SDK refreshes
//  the session before the function is called (#287): what the user reads,
//  whether they stay signed in, and what is reported, for each way the
//  refresh can end. MockURLProtocol stands in for GoTrue's /token and
//  /logout and for the delete-account function; the SDK in between is real.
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
    }

    /// The version header GoTrue echoes with a `{code, message}` error body.
    private static let versioned = ["Content-Type": "application/json", "X-Supabase-Api-Version": "2024-01-01"]
    private static let unversioned = ["Content-Type": "application/json"]

    /// Deletes with an expired access token. `stubRefresh` queues what the
    /// token endpoint does; the function answers 204 if it is asked.
    private func deleteAfterRefresh(_ stubRefresh: () throws -> Void) async throws -> Result {
        MockURLProtocol.reset()
        defer { MockURLProtocol.reset() }
        let auth = try makeTestAuthClient(session: makeTestSession(expiresIn: -3600))
        let urlSession = MockURLProtocol.makeSession()
        let service = AccountService(
            auth: auth,
            functionsURL: URL(string: "https://example.supabase.co/functions/v1")!,
            anonKey: "test-anon-key",
            fetch: { try await urlSession.data(for: $0) }
        )
        let (telemetry, sink) = makeRecordingTelemetry()
        let viewModel = AccountViewModel(
            accountService: service, sessionStore: SessionStore(auth: auth), telemetry: telemetry
        )
        try stubRefresh()
        let bearers = Captured<[String?]>([])
        MockURLProtocol.stub(statusCode: 204, body: Data()) { request in
            guard request.url?.lastPathComponent == "delete-account" else { return }
            bearers.set(bearers.get() + [request.value(forHTTPHeaderField: "Authorization")])
        }
        MockURLProtocol.stub(statusCode: 204, body: Data()) // the /logout after a success

        viewModel.confirmRequested()
        viewModel.proceed()
        await viewModel.waitForPendingDeleteForTesting()
        return Result(
            state: viewModel.state,
            keepsSession: auth.currentSession != nil,
            reports: sink.reports,
            deleteBearers: bearers.get()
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
            // Shapes the SDK reads no code from: the pre-2024 body, whose
            // `code` is a number, and the OAuth one.
            (400, Self.unversioned,
             #"{"code":400,"error_code":"refresh_token_not_found","msg":"x"}"#, true, "unexpected_failure"),
            (400, Self.unversioned,
             #"{"error":"invalid_grant","error_description":"x"}"#, true, "unknown")
        ]
        for refusal in refusals {
            let result = try await deleteAfterRefresh {
                MockURLProtocol.stub(
                    statusCode: refusal.status, headers: refusal.headers, body: Data(refusal.body.utf8)
                )
            }
            #expect(result.state == .failed(.signInAgain), "\(refusal.body)")
            #expect(result.keepsSession == refusal.keepsSession, "\(refusal.body)")
            #expect(result.reports == [report(refusal.code)], "\(refusal.body)")
            #expect(result.deleteBearers.isEmpty, "\(refusal.body)")
        }
    }

    /// protects=#287: a refresh that failed without the server judging the
    /// session keeps the unreachable line and the session: offline (no
    /// report, #276), a timeout, a rate limit, too many refreshes at once, a
    /// server error, and a 401 or 403 with no Auth code in it (a gateway or
    /// a captive portal);
    /// fails_when=any of them tells the user to sign in again, drops the
    /// session, deletes anyway, or an offline refresh sends a report;
    /// no_claim=which codes a real outage produces on device.
    @Test func aRefreshThatWasNotRefusedStaysUnreachable() async throws {
        // Two each: the SDK retries these once, about a second later.
        for (code, reported) in [(URLError.Code.notConnectedToInternet, false), (.timedOut, true)] {
            let result = try await deleteAfterRefresh {
                for _ in 0..<2 { MockURLProtocol.fail(with: URLError(code)) }
            }
            #expect(result.state == .failed(.unreachable), "\(code)")
            #expect(result.keepsSession, "\(code)")
            #expect(result.reports == (reported ? [report(String(code.rawValue))] : []), "\(code)")
            #expect(result.deleteBearers.isEmpty, "\(code)")
        }

        let answers: [(status: Int, body: String, attempts: Int, code: String)] = [
            (429, #"{"code":"over_request_rate_limit","message":"x"}"#, 1, "over_request_rate_limit"),
            (409, #"{"code":"conflict","message":"x"}"#, 1, "conflict"),
            (500, #"{"code":"unexpected_failure","message":"x"}"#, 2, "unexpected_failure"),
            (401, #"{"message":"Invalid API key"}"#, 1, "unknown"),
            (403, "<html>", 1, "unexpected_failure")
        ]
        for answer in answers {
            let result = try await deleteAfterRefresh {
                for _ in 0..<answer.attempts {
                    MockURLProtocol.stub(
                        statusCode: answer.status, headers: Self.versioned, body: Data(answer.body.utf8)
                    )
                }
            }
            #expect(result.state == .failed(.unreachable), "\(answer.status)")
            #expect(result.keepsSession, "\(answer.status)")
            #expect(result.reports == [report(answer.code)], "\(answer.status)")
            #expect(result.deleteBearers.isEmpty, "\(answer.status)")
        }
    }

    /// protects=#287: a refresh that works is invisible: the delete goes out
    /// with the new access token, ends on `.deleted`, clears the session and
    /// sends no report;
    /// fails_when=the refresh leg blocks a good session, or the expired
    /// token is sent;
    /// no_claim=the hosted token endpoint's own answer.
    @Test func aRefreshThatWorksGoesOnToDelete() async throws {
        let fresh = makeTestSession(accessToken: "fresh-access-token")
        let result = try await deleteAfterRefresh {
            MockURLProtocol.stub(body: try AuthClient.Configuration.jsonEncoder.encode(fresh))
        }
        #expect(result.state == .deleted(.deleted))
        #expect(result.keepsSession == false)
        #expect(result.reports.isEmpty)
        #expect(result.deleteBearers == ["Bearer fresh-access-token"])
    }
}

}
