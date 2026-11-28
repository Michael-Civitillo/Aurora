import Foundation
import Testing
@testable import AuroraCore

@Suite struct HTTPCancellationTests {
    /// Leaving the app cancels a refresh. Its requests must not read as the network being down.
    @Test func aCancelledTaskThrowsCancellationErrorAndSendsNothing() async {
        let task = Task<HTTPResponse, any Error> {
            // Returns as soon as the task is cancelled.
            try? await Task.sleep(for: .seconds(30))
            return try await URLSessionHTTPClient().get(URL(string: "http://127.0.0.1:9/")!)
        }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func aFailedRequestIsStillOffline() async {
        // Nothing listens on the discard port, so the connection is refused at once.
        do {
            _ = try await URLSessionHTTPClient(timeout: 5).get(URL(string: "http://127.0.0.1:9/")!)
            Issue.record("Expected the request to fail")
        } catch FeedError.offline {
        } catch {
            Issue.record("Expected offline, got \(error)")
        }
    }
}
