import Foundation
import Synchronization

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// What is asked of the package repository: url, within timeout (seconds without a byte, as desktop's transfer
/// timeout), and an answer of at most maxBytes
public struct RepositoryRequest: Sendable, Hashable {
    public var url: URL
    public var timeout: TimeInterval
    public var maxBytes: Int

    public init(url: URL, timeout: TimeInterval, maxBytes: Int) {
        self.url = url
        self.timeout = timeout
        self.maxBytes = maxBytes
    }
}

/// Downloads a request's answer whole; throws for anything but the whole of a successful answer
public typealias RepositoryFetch = @Sendable (RepositoryRequest) async throws -> Data

/// Why PackageRepository.https gave no answer, beside URLSession's own errors
public enum RepositoryFetchError: Error, Sendable, Hashable {
    /// Not HTTPS to the repository's hosts, or a redirect elsewhere
    case notAllowed
    case tooManyRedirects
    case tooLarge
    case status(Int)
}

/// An answer's bytes so far, refused once they are more than maxBytes
struct CappedData {
    let maxBytes: Int
    private(set) var data = Data()

    init(maxBytes: Int) { self.maxBytes = maxBytes }

    mutating func append(_ more: Data) throws(RepositoryFetchError) {
        if data.count + more.count > maxBytes { throw .tooLarge }
        data.append(more)
    }
}

extension PackageRepository {
    /// The fetch the app uses: HTTPS to hosts only, each redirect checked before it is followed, no cache or cookies,
    /// and a User-Agent the same for every copy, so that a request tells GitHub nothing about the player or the device.
    /// Nothing of an answer is logged.
    public static let https: RepositoryFetch = { request in try await HTTPSFetch(request).run() }
}

private final class HTTPSFetch: NSObject, URLSessionDataDelegate, Sendable {
    private struct State {
        var received: CappedData
        var redirects = 0
        var failure: RepositoryFetchError?
        var continuation: CheckedContinuation<Data, any Error>?
        // The answer, should it come before the continuation is kept: a cancellation can end the task that soon
        var early: Result<Data, any Error>?
    }

    private let request: RepositoryRequest
    // The delegate's calls come on the session's queue, a cancellation from any thread
    private let state: Mutex<State>

    init(_ request: RepositoryRequest) {
        self.request = request
        state = Mutex(State(received: CappedData(maxBytes: request.maxBytes)))
    }

    func run() async throws -> Data {
        guard PackageRepository.allowed(request.url) else { throw RepositoryFetchError.notAllowed }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = request.timeout
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        let task = session.dataTask(with: urlRequest(request.url))
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let early = state.withLock { state in
                    if state.early == nil { state.continuation = continuation }
                    return state.early
                }
                if let early { continuation.resume(with: early) } else { task.resume() }
                // The session holds its delegate until it is invalidated; this lets the task finish first
                session.finishTasksAndInvalidate()
            }
        } onCancel: {
            task.cancel()
        }
    }

    private func urlRequest(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: self.request.timeout)
        request.setValue("Mudlet", forHTTPHeaderField: "User-Agent")
        // URLSession would otherwise send the languages the app is shown in, which are the player's
        request.setValue("*", forHTTPHeaderField: "Accept-Language")
        return request
    }

    private func fail(_ failure: RepositoryFetchError) {
        state.withLock { if $0.failure == nil { $0.failure = failure } }
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        let redirects = state.withLock {
            $0.redirects += 1
            return $0.redirects
        }
        if redirects > PackageRepository.maxRedirects {
            fail(.tooManyRedirects)
            completionHandler(nil)
        } else if let url = newRequest.url, PackageRepository.allowed(url) {
            completionHandler(urlRequest(url))
        } else {
            fail(.notAllowed)
            completionHandler(nil)
        }
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status != 200 {
            fail(.status(status))
        } else if response.expectedContentLength > Int64(request.maxBytes) {
            fail(.tooLarge)
        }
        completionHandler(state.withLock { $0.failure == nil } ? .allow : .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let tooLarge = state.withLock { state in
            do throws(RepositoryFetchError) {
                try state.received.append(data)
                return false
            } catch {
                if state.failure == nil { state.failure = error }
                return true
            }
        }
        if tooLarge { dataTask.cancel() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let continuation = state.withLock { state in
            let result: Result<Data, any Error> =
                if let failure = state.failure { .failure(failure) }
                else if let error { .failure(error) }
                else { .success(state.received.data) }
            defer { state.continuation = nil }
            if state.continuation == nil { state.early = result }
            return state.continuation.map { ($0, result) }
        }
        if let (continuation, result) = continuation { continuation.resume(with: result) }
    }
}
