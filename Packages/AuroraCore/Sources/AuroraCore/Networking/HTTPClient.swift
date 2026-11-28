import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The part of an HTTP response the feed clients need.
public struct HTTPResponse: Sendable {
    public let statusCode: Int
    public let data: Data

    public init(statusCode: Int, data: Data) {
        self.statusCode = statusCode
        self.data = data
    }
}

/// Fetches a URL. Feed clients depend on this instead of `URLSession` so tests can
/// hand them recorded responses.
public protocol HTTPClient: Sendable {
    func get(_ url: URL) async throws -> HTTPResponse
}

/// Why a feed could not be read. Views turn these into friendly messages.
public enum FeedError: Error, Equatable, Sendable {
    /// The request never completed: no network, DNS failure, timeout.
    case offline(String)
    /// The service asked us to slow down (HTTP 429).
    case rateLimited
    /// The service answered with an error status.
    case server(status: Int)
    /// The response arrived but was not in the expected shape.
    case unreadable(String)
    /// The request could not be built.
    case invalidRequest
}

extension FeedError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .offline: "Can't reach the service right now."
        case .rateLimited: "The service is busy. Trying again shortly."
        case .server(let status): "The service returned an error (\(status))."
        case .unreadable: "The service sent something unexpected."
        case .invalidRequest: "That request could not be made."
        }
    }
}

/// `HTTPClient` backed by `URLSession`.
public struct URLSessionHTTPClient: HTTPClient {
    /// Sent with every request so feed operators can tell which app is calling.
    public static let defaultUserAgent = "Aurora (open-source family hub)"

    private let session: URLSession
    private let userAgent: String
    private let accept: String

    /// - Parameter accept: The kind of response to ask for. Feeds answer JSON; a web page
    ///   that refuses to serve JSON needs "text/html".
    public init(userAgent: String = URLSessionHTTPClient.defaultUserAgent, timeout: TimeInterval = 20, accept: String = "application/json") {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout * 2
        self.session = URLSession(configuration: configuration)
        self.userAgent = userAgent
        self.accept = accept
    }

    /// Throws `CancellationError` when the task is cancelled, as when the app leaves the
    /// screen, so callers can tell that apart from a network failure.
    public func get(_ url: URL) async throws -> HTTPResponse {
        try Task.checkCancellation()
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(accept, forHTTPHeaderField: "Accept")

        let running = RunningTask()
        do {
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<HTTPResponse, any Error>) in
                    let task = session.dataTask(with: request) { data, response, error in
                        if let error {
                            continuation.resume(throwing: FeedError.offline(error.localizedDescription))
                        } else if let http = response as? HTTPURLResponse {
                            continuation.resume(returning: HTTPResponse(statusCode: http.statusCode, data: data ?? Data()))
                        } else {
                            continuation.resume(throwing: FeedError.offline("No HTTP response"))
                        }
                    }
                    running.start(task)
                }
            } onCancel: {
                running.cancel()
            }
        } catch {
            // A request cut short on purpose is not a network failure.
            if Task.isCancelled { throw CancellationError() }
            throw error
        }
    }
}

/// Holds the in-flight task so cancelling the Swift task cancels the request.
private final class RunningTask: @unchecked Sendable {
    private let lock = NSLock()
    private var task: URLSessionDataTask?
    private var isCancelled = false

    func start(_ newTask: URLSessionDataTask) {
        lock.lock()
        task = newTask
        let cancelNow = isCancelled
        lock.unlock()
        newTask.resume()
        if cancelNow { newTask.cancel() }
    }

    func cancel() {
        lock.lock()
        isCancelled = true
        let current = task
        lock.unlock()
        current?.cancel()
    }
}

extension HTTPResponse {
    /// Returns the body for a 2xx response and throws the matching `FeedError` otherwise.
    func successBody() throws -> Data {
        switch statusCode {
        case 200..<300: return data
        case 429: throw FeedError.rateLimited
        default: throw FeedError.server(status: statusCode)
        }
    }
}

extension JSONDecoder {
    /// Decodes `Value` and reports failures as `FeedError.unreadable`.
    func decodeFeed<Value: Decodable>(_ type: Value.Type, from data: Data) throws -> Value {
        do {
            return try decode(type, from: data)
        } catch {
            throw FeedError.unreadable(String(describing: error))
        }
    }
}
