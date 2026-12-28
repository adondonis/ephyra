#if os(iOS)
import EphyraCore
import Foundation
import Synchronization

/// Hands downloads to the system, which goes on with them while the app is suspended or closed.
///
/// There is one for all accounts, because the system allows a single session for each name.
@MainActor
public final class BackgroundDownloader: FileDownloader {
    public static let shared = BackgroundDownloader(root: .applicationSupportDirectory)

    private struct Key: Hashable {
        let folder: String
        let id: String

        init(folder: String, id: String) { (self.folder, self.id) = (folder, id) }

        /// From the description of a task, which the system keeps with it.
        init?(_ description: String?) {
            guard let parts = description?.split(separator: "/"), parts.count == 2 else { return nil }
            self.init(folder: String(parts[0]), id: String(parts[1]))
        }

        var description: String { "\(folder)/\(id)" }
    }

    private let session: URLSession
    private var handlers: [String: (DownloadEvent, String) -> Void] = [:]
    private var tasks: [Key: URLSessionTask] = [:]
    private var findingTasks: Task<Void, Never>?

    /// - Parameter root: Holds the folders of the accounts.
    private init(root: URL) {
        let configuration = URLSessionConfiguration.background(withIdentifier: "dev.ephyra.Ephyra.downloads")
        // The files are found at the next launch, so there is no need to wake the app for them.
        configuration.sessionSendsLaunchEvents = false
        // The server may have to convert each one.
        configuration.httpMaximumConnectionsPerHost = 3
        configuration.urlCache = nil
        let delegate = Delegate(root: root)
        session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        delegate.onEvent.withLock { onEvent in
            onEvent = { [weak self] description, task, event in
                Task { @MainActor in self?.handle(event, for: description, task: task) }
            }
        }
    }

    private func handle(_ event: DownloadEvent?, for description: String?, task: Int) {
        guard let key = Key(description) else { return }
        if case .progress = event {} else if tasks[key]?.taskIdentifier == task { tasks[key] = nil }
        if let event { handlers[key.folder]?(event, key.id) }
    }

    public func listen(in folder: String, handler: ((DownloadEvent, String) -> Void)?) {
        handlers[folder] = handler
    }

    public func running(in folder: String) async -> Set<String> {
        if findingTasks == nil {
            findingTasks = Task {
                for task in await session.allTasks where task.state == .running || task.state == .suspended {
                    if let key = Key(task.taskDescription), tasks[key] == nil { tasks[key] = task }
                }
            }
        }
        await findingTasks?.value
        return Set(tasks.keys.filter { $0.folder == folder }.map(\.id))
    }

    public func start(_ request: URLRequest, id: String, in folder: String) {
        let key = Key(folder: folder, id: id)
        guard tasks[key] == nil else { return }
        let task = session.downloadTask(with: request)
        task.taskDescription = key.description
        tasks[key] = task
        task.resume()
    }

    public func cancel(_ ids: Set<String>, in folder: String) {
        for id in ids { tasks.removeValue(forKey: Key(folder: folder, id: id))?.cancel() }
    }
}

/// Runs on a queue of the session.
private final class Delegate: NSObject, URLSessionDownloadDelegate, Sendable {
    /// With the description and number of the task. The event is nil after canceling.
    let onEvent = Mutex<(@Sendable (String?, Int, DownloadEvent?) -> Void)?>(nil)
    private let root: URL
    /// What was last reported for each task, to report only steps that can be seen.
    private let reported = Mutex<[Int: Double]>([:])

    init(root: URL) { self.root = root }

    private func send(_ event: DownloadEvent?, for task: URLSessionTask) {
        onEvent.withLock { $0 }?(task.taskDescription, task.taskIdentifier, event)
    }

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let progress = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        let isStep = reported.withLock { reported in
            guard progress - (reported[downloadTask.taskIdentifier] ?? 0) >= 0.1 else { return false }
            reported[downloadTask.taskIdentifier] = progress
            return true
        }
        if isStep { send(.progress(progress), for: downloadTask) }
    }

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL
    ) {
        let response = downloadTask.response as? HTTPURLResponse
        let status = response?.statusCode ?? 0
        guard status == 200 || status == 206 else {
            return send(
                .failed(status == 401 ? JellyfinError.unauthorized : JellyfinError.http(status: status)),
                for: downloadTask
            )
        }
        guard let parts = downloadTask.taskDescription?.split(separator: "/"), parts.count == 2 else { return }
        let name = "\(parts[1]).\(AudioFileType.fileExtension(mimeType: response?.mimeType))"
        let file = root.appending(path: "\(parts[0])/Downloads/\(name)")
        do {
            // Before returning, because the system deletes its file then.
            try? FileManager.default.removeItem(at: file)
            try FileManager.default.moveItem(at: location, to: file)
            send(.finished(file: name), for: downloadTask)
        } catch {
            send(.failed(error), for: downloadTask)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        reported.withLock { $0[task.taskIdentifier] = nil }
        // Without an error, the file was handled above.
        guard let error else { return }
        send((error as? URLError)?.code == .cancelled ? nil : .failed(error), for: task)
    }
}
#endif
