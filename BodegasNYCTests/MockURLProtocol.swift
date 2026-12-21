import Foundation

/// A `URLProtocol` stub so networking-layer tests can verify request shape
/// (method/path/headers/body) and response decoding without a live
/// Supabase project. `URLSession` instantiates protocol instances
/// internally, so the stub queue and request log necessarily live in
/// process-wide static state, guarded by a lock — call `reset()` between
/// tests, and put tests that use this in a `@Suite(.serialized)` suite so
/// they can't steal each other's stubbed responses.
final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    struct Stub: Sendable {
        var statusCode: Int
        var headers: [String: String]
        var body: Data
        var onRequest: (@Sendable (URLRequest) -> Void)?
        var gate: StubGate?
        /// Fail the request with this instead of answering it.
        var error: URLError?
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var stubs: [Stub] = []

    /// `gate`: hold the response back until `gate.open()`, without blocking
    /// the loading thread, to stand in for a stalled request. `onRequest`
    /// still runs at once, so a test can tell the request has started.
    static func stub(
        statusCode: Int = 200,
        headers: [String: String] = ["Content-Type": "application/json"],
        body: Data,
        gate: StubGate? = nil,
        onRequest: (@Sendable (URLRequest) -> Void)? = nil
    ) {
        lock.withLock {
            stubs.append(Stub(
                statusCode: statusCode, headers: headers, body: body, onRequest: onRequest, gate: gate
            ))
        }
    }

    /// Queues a failure in place of an answer: the request gets no
    /// response and URLSession throws `error`, as it does for a phone with
    /// no signal (#276). The status, headers and body are never sent.
    static func fail(
        with error: URLError,
        gate: StubGate? = nil,
        onRequest: (@Sendable (URLRequest) -> Void)? = nil
    ) {
        lock.withLock {
            stubs.append(Stub(
                statusCode: 0, headers: [:], body: Data(), onRequest: onRequest, gate: gate, error: error
            ))
        }
    }

    static func reset() {
        lock.withLock { stubs.removeAll() }
    }

    static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let stub: Stub? = Self.lock.withLock {
            guard !Self.stubs.isEmpty else { return nil }
            return Self.stubs.removeFirst()
        }
        guard let stub else {
            client?.urlProtocol(self, didFailWithError: URLError(.unknown))
            return
        }
        stub.onRequest?(Self.materializingBody(of: request))
        guard let gate = stub.gate else {
            respond(with: stub)
            return
        }
        // Client callbacks belong on the loading thread, so the held
        // response hops back to it when the gate opens.
        heldStub = stub
        // Only used to schedule onto; `Thread` isn't `Sendable`.
        nonisolated(unsafe) let loadingThread = Thread.current
        gate.whenOpen { [self] in
            perform(#selector(respondWithHeldStub), on: loadingThread, with: nil, waitUntilDone: false)
        }
    }

    override func stopLoading() {
        heldStub = nil
    }

    nonisolated(unsafe) private var heldStub: Stub?

    @objc private func respondWithHeldStub() {
        guard let stub = heldStub else { return }
        heldStub = nil
        respond(with: stub)
    }

    private func respond(with stub: Stub) {
        if let error = stub.error {
            client?.urlProtocol(self, didFailWithError: error)
            return
        }
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://example.supabase.co")!,
            statusCode: stub.statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: stub.headers
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: stub.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    /// `URLSession` commonly moves a request's body from `httpBody` into
    /// `httpBodyStream` before handing the request to a custom
    /// `URLProtocol` — a well-known footgun for `URLProtocol`-based
    /// mocking. Returns a copy with `httpBody` populated from the stream
    /// when that's where the body actually ended up, so callers can just
    /// read `.httpBody` without knowing which path it came in on.
    private static func materializingBody(of request: URLRequest) -> URLRequest {
        guard request.httpBody == nil, let stream = request.httpBodyStream else {
            return request
        }
        var request = request
        stream.open()
        defer { stream.close() }
        var data = Data()
        let bufferSize = 4096
        var buffer = [UInt8](repeating: 0, count: bufferSize)
        while stream.hasBytesAvailable {
            let bytesRead = stream.read(&buffer, maxLength: bufferSize)
            guard bytesRead > 0 else { break }
            data.append(buffer, count: bytesRead)
        }
        request.httpBody = data
        return request
    }
}

/// Holds a `MockURLProtocol` stub's response until `open()`. Opening twice,
/// or opening before the request arrives, is fine.
final class StubGate: @unchecked Sendable {
    private let lock = NSLock()
    private var isOpen = false
    private var waiting: [@Sendable () -> Void] = []

    func open() {
        let released: [@Sendable () -> Void] = lock.withLock {
            isOpen = true
            defer { waiting = [] }
            return waiting
        }
        released.forEach { $0() }
    }

    func whenOpen(_ action: @escaping @Sendable () -> Void) {
        let runNow: Bool = lock.withLock {
            if isOpen { return true }
            waiting.append(action)
            return false
        }
        if runNow { action() }
    }
}

/// A lock-protected box for values a `@Sendable` stub closure needs to hand
/// back to the test that installed it — a bare local `var` can't be mutated
/// from inside `@Sendable` closure under Swift 6 strict concurrency.
final class Captured<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value

    init(_ value: Value) {
        self.value = value
    }

    func set(_ newValue: Value) {
        lock.withLock { value = newValue }
    }

    func get() -> Value {
        lock.withLock { value }
    }
}
