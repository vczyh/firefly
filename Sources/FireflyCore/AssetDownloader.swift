import Foundation

public protocol AssetDownloading: Sendable {
    func download(from url: URL, to destination: URL, progress: @escaping @Sendable (Double) -> Void) async throws
}

/// Each download owns its delegate and session; Foundation serializes delegate callbacks.
public final class AssetDownloader: NSObject, AssetDownloading, URLSessionDownloadDelegate, @unchecked Sendable {
    private let version: String
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?
    private var destination: URL?
    private var progressHandler: (@Sendable (Double) -> Void)?

    public init(version: String = AppMetadata.currentVersion) {
        self.version = version
    }

    public func download(from url: URL, to destination: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        let worker = AssetDownloader(version: version)
        try await worker.perform(url: url, destination: destination, progress: progress)
    }

    private func perform(url: URL, destination: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            self.continuation = continuation
            self.destination = destination
            progressHandler = progress
            lock.unlock()
            let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
            var request = URLRequest(url: url)
            request.setValue("Firefly/\(version)", forHTTPHeaderField: "User-Agent")
            session.downloadTask(with: request).resume()
            session.finishTasksAndInvalidate()
        }
    }

    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                           didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                           totalBytesExpectedToWrite: Int64) {
        lock.lock()
        let handler = progressHandler
        lock.unlock()
        if totalBytesExpectedToWrite > 0 {
            handler?(min(1, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
        }
    }

    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        do {
            guard let response = downloadTask.response as? HTTPURLResponse, (200...299).contains(response.statusCode) else {
                throw UpdateError.message("The download server returned an unsuccessful response.")
            }
            lock.lock()
            let target = destination
            lock.unlock()
            guard let target else { throw UpdateError.message("Download destination is missing.") }
            try FileManager.default.moveItem(at: location, to: target)
            finish(.success(()))
        } catch { finish(.failure(error)) }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        // A successful download has already consumed the continuation after moving the file.
        finish(.failure(error ?? UpdateError.message("The download completed without a file.")))
    }

    private func finish(_ result: Result<Void, Error>) {
        lock.lock()
        let pending = continuation
        continuation = nil
        progressHandler = nil
        lock.unlock()
        pending?.resume(with: result)
    }
}
