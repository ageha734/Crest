import Foundation
import Synchronization

/// Downloads the filter lists the core says are due, the catalog's and the ones
/// the person added, and hands each one back to the core, which keeps it,
/// converts it and decides when it is due again. The
/// updater only fetches, with the validators the core gives, so a list that has
/// not changed costs a conditional request. It asks when the app starts, every
/// hour while it runs, and whenever the lists change, so a list the person adds
/// or turns on arrives at once. It sends no cookies or stored credentials,
/// follows redirects to https addresses alone, and stops a download that
/// grows past what the core keeps.
@MainActor
final class BrowserFilterListUpdater {
    // MARK: - Types

    /// Receives response chunks directly via `URLSessionDataDelegate` instead
    /// of iterating `AsyncBytes` one byte at a time, while enforcing HTTPS-only
    /// redirects and stopping immediately when a body grows past `maximumBytes`.
    private final class BoundedDownload: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        enum Outcome: Sendable {
            case fetched(Data, entityTag: String?, lastModified: String?)
            case notModified
            case tooLarge
            case failed
        }

        private struct State {
            var response: HTTPURLResponse?
            var data = Data()
            var finished = false
            var continuation: CheckedContinuation<Outcome, Never>?
        }

        private let maximumBytes: Int
        private let state = Mutex(State())

        init(maximumBytes: Int) {
            self.maximumBytes = maximumBytes
        }

        func run(_ request: URLRequest, in session: URLSession) async -> Outcome {
            let task = session.dataTask(with: request)
            task.delegate = self
            return await withTaskCancellationHandler {
                await withCheckedContinuation { continuation in
                    let shouldStart = state.withLock { current -> Bool in
                        if current.finished { return false }
                        current.continuation = continuation
                        return true
                    }
                    if shouldStart {
                        task.resume()
                    } else {
                        continuation.resume(returning: .failed)
                    }
                }
            } onCancel: {
                task.cancel()
            }
        }

        private func finish(_ outcome: Outcome, task: URLSessionTask? = nil) {
            let continuation = state.withLock { current -> CheckedContinuation<Outcome, Never>? in
                guard !current.finished else { return nil }
                current.finished = true
                current.data = Data()
                let pending = current.continuation
                current.continuation = nil
                return pending
            }
            if continuation != nil {
                task?.cancel()
                continuation?.resume(returning: outcome)
            }
        }

        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            completionHandler(request.url?.webScheme?.isSecure == true ? request : nil)
        }

        func urlSession(
            _ session: URLSession,
            dataTask: URLSessionDataTask,
            didReceive response: URLResponse,
            completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
        ) {
            guard let http = response as? HTTPURLResponse else {
                completionHandler(.cancel)
                finish(.failed)
                return
            }
            if http.statusCode == 304 {
                completionHandler(.cancel)
                finish(.notModified)
                return
            }
            guard http.statusCode == 200 else {
                completionHandler(.cancel)
                finish(.failed)
                return
            }
            if http.expectedContentLength > maximumBytes {
                completionHandler(.cancel)
                finish(.tooLarge)
                return
            }
            let capacity = Int(min(max(http.expectedContentLength, 64 * 1024), Int64(maximumBytes)))
            state.withLock { current in
                current.response = http
                current.data.reserveCapacity(capacity)
            }
            completionHandler(.allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
            let exceeded = state.withLock { current -> Bool in
                guard !current.finished else { return false }
                if current.data.count + chunk.count > maximumBytes {
                    return true
                }
                current.data.append(chunk)
                return false
            }
            if exceeded {
                finish(.tooLarge, task: dataTask)
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
            if error != nil {
                finish(.failed)
                return
            }
            let result = state.withLock { current -> (Outcome, CheckedContinuation<Outcome, Never>?)? in
                guard !current.finished else { return nil }
                current.finished = true
                let continuation = current.continuation
                current.continuation = nil
                let payload = current.data
                current.data = Data()
                let entityTag = current.response?.value(forHTTPHeaderField: "ETag")
                let lastModified = current.response?.value(forHTTPHeaderField: "Last-Modified")
                return (.fetched(payload, entityTag: entityTag, lastModified: lastModified), continuation)
            }
            result?.1?.resume(returning: result!.0)
        }
    }

    // MARK: - Static Variables

    private static let interval: Duration = .seconds(60 * 60)
    /// How long a list's server may go silent before the update gives up.
    private static let requestTimeout: TimeInterval = 60
    /// The most a list may hold, as the core keeps it.
    nonisolated private static let maximumBytes = CapacityLimits.current.filterListBytes

    // MARK: - Variables

    private let core: CrestCore
    private let session: URLSession
    private var schedule: Task<Void, Never>?
    private var isChecking = false
    /// Whether a check came in while one ran.
    private var checksAgain = false

    // MARK: - Initializers

    init(core: CrestCore) {
        self.core = core
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = Self.requestTimeout
        session = URLSession(configuration: configuration)
    }

    // MARK: - Actions - Scheduling

    /// Checks now, then every hour and whenever the lists or Super Copy
    /// change, until the updater goes away.
    func start() {
        guard schedule == nil else { return }
        schedule = Task { [weak self] in
            while !Task.isCancelled {
                await self?.check()
                try? await Task.sleep(for: Self.interval)
            }
        }
        checkWhenListsChange()
    }

    /// Checks again once the core's lists change, or Super Copy, which keeps
    /// a list of its own, watching again first so a change during the check
    /// is not missed. The core answers only what is due, so a change a
    /// download made asks for nothing more.
    private func checkWhenListsChange() {
        withObservationTracking {
            _ = core.state.filterLists
            _ = core.state.linkPreferences?.cleansCopiedLinks
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.schedule?.isCancelled == false else { return }
                self.checkWhenListsChange()
                await self.check()
            }
        }
    }

    /// Downloads each list due now, one at a time, and asks again when a check
    /// came in meanwhile.
    func check() async {
        guard !isChecking else {
            checksAgain = true
            return
        }
        isChecking = true
        defer { isChecking = false }
        repeat {
            checksAgain = false
            for fetch in (try? core.query(DueFilterDownloads())) ?? [] {
                await download(fetch)
            }
        } while checksAgain
    }

    // MARK: - Actions - Downloading

    private func download(_ fetch: FilterDownload) async {
        _ = try? core.send(await Self.outcome(of: fetch, in: session))
    }

    /// What the download of `fetch` brought, as the intent that tells the
    /// core. The body is accumulated in chunks off the main actor and stopped
    /// immediately if it grows past `maximumBytes`.
    nonisolated private static func outcome(of fetch: FilterDownload, in session: URLSession) async -> any Intent {
        guard let url = URL(string: fetch.url) else { return FilterDownloadFailed(id: fetch.id) }
        var request = URLRequest(url: url)
        if let entityTag = fetch.entityTag { request.setValue(entityTag, forHTTPHeaderField: "If-None-Match") }
        if let lastModified = fetch.lastModified {
            request.setValue(lastModified, forHTTPHeaderField: "If-Modified-Since")
        }
        let download = BoundedDownload(maximumBytes: maximumBytes)
        switch await download.run(request, in: session) {
        case .notModified:
            return FilterDownloadNotModified(id: fetch.id)
        case .tooLarge:
            return FilterDownloadTooLarge(id: fetch.id)
        case .failed:
            return FilterDownloadFailed(id: fetch.id)
        case .fetched(let data, let entityTag, let lastModified):
            guard let text = String(data: data, encoding: .utf8) else { return FilterDownloadFailed(id: fetch.id) }
            return FilterDownloadFetched(
                id: fetch.id, text: text,
                entityTag: entityTag,
                lastModified: lastModified)
        }
    }
}
