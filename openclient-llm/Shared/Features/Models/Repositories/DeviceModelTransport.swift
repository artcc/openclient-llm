//
//  DeviceModelTransport.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation
import Synchronization

nonisolated struct DeviceModelRequest: Sendable {
    let url: URL
    let size: Int64?
    let offset: Int64
    let logContext: String

    var limit: Int64 { (size ?? 1_000_000) - offset }

    init(offer: DeviceModelOffer, file: DeviceModelPlan.File? = nil, offset: Int64 = 0) throws {
        guard offer.isTrusted, let hub = URL(string: "https://huggingface.co") else {
            throw DeviceModelStoreError.invalidMetadata
        }
        if let file {
            try file.validate()
            guard offset >= 0, offset < file.size, file.name.wholeMatch(of: /[a-zA-Z0-9_.-]+/) != nil,
                  !file.name.contains(".."), file.name != "." else { throw DeviceModelStoreError.invalidMetadata }
            url = hub.appending(path: offer.repoID).appending(component: "resolve")
                .appending(component: offer.commit).appending(component: file.name)
        } else {
            guard offset == 0 else { throw DeviceModelStoreError.invalidRange }
            url = hub.appending(path: "api/models").appending(path: offer.repoID)
                .appending(component: "revision").appending(component: offer.commit)
                .appending(queryItems: [URLQueryItem(name: "blobs", value: "true")])
        }
        self.size = file?.size
        self.offset = offset
        let asset = file.map(DeviceModelDownloadLog.asset) ?? "listing"
        logContext = "Model Hub release=\(DeviceModelDownloadLog.release(offer)) asset=\(asset) offset=\(offset)"
    }

    func request(to destination: URL) -> URLRequest {
        var request = URLRequest(url: destination, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if offset > 0 { request.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range") }
        return request
    }

    func allows(_ destination: URL) -> Bool {
        if destination == url { return true }
        guard size != nil, destination.scheme == "https", destination.user == nil,
              destination.password == nil, destination.port == nil || destination.port == 443,
              destination.fragment == nil, let host = destination.host?.lowercased(),
              destination.absoluteString.utf8.count <= 16_384 else { return false }
        let path = destination.path(percentEncoded: true)
        guard path.wholeMatch(of: /[a-zA-Z0-9_~.\/-]+/) != nil, !path.contains("..") else { return false }
        switch host {
        case "huggingface.co":
            let original = url.pathComponents
            guard original.count == 6 else { return false }
            let cache = ["/", "api", "resolve-cache", "models", original[1], original[2], original[4], original[5]]
            return destination.pathComponents == cache || destination.pathComponents == original
        case "us.aws.cdn.hf.co", "cas-bridge.xethub.hf.co", "cdn-lfs.huggingface.co", "cdn-lfs.hf.co",
             "cdn-lfs-us-1.hf.co", "cdn-lfs-eu-1.hf.co":
            return true
        default:
            return false
        }
    }

    func validate(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse, let destination = http.url, allows(destination),
              (http.value(forHTTPHeaderField: "Content-Encoding") ?? "identity").lowercased() == "identity"
        else { throw DeviceModelStoreError.transfer }
        if offset > 0, let size {
            guard [200, 206, 416].contains(http.statusCode) else { throw DeviceModelStoreError.transfer }
            guard http.statusCode == 206,
                  http.value(forHTTPHeaderField: "Content-Range") == "bytes \(offset)-\(size - 1)/\(size)" else {
                throw DeviceModelStoreError.invalidRange
            }
        } else {
            guard http.statusCode == 200, http.value(forHTTPHeaderField: "Content-Range") == nil else {
                throw DeviceModelStoreError.transfer
            }
        }
        if size == nil, http.mimeType != "application/json" { throw DeviceModelStoreError.invalidMetadata }
        if http.expectedContentLength >= 0 {
            guard http.expectedContentLength <= limit, size == nil || http.expectedContentLength == limit else {
                throw DeviceModelStoreError.integrity
            }
        }
    }
}

nonisolated protocol DeviceModelTransport: Sendable {
    func fetch(
        _ request: DeviceModelRequest,
        to output: FileHandle?,
        progress: @escaping @Sendable (Int64) -> Void
    ) async throws -> Data
}

nonisolated struct DeviceModelHub: DeviceModelTransport {
    func fetch(
        _ request: DeviceModelRequest,
        to output: FileHandle?,
        progress: @escaping @Sendable (Int64) -> Void
    ) async throws -> Data {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForResource = 7_200
        let active = Mutex<URLSessionTask?>(nil)
        let result: Data = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let delegate = Transfer(request, output: output, progress: progress, continuation: continuation)
                let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
                let task = session.dataTask(with: request.request(to: request.url))
                active.withLock { $0 = task }
                if Task.isCancelled { task.cancel() } else { task.resume() }
                session.finishTasksAndInvalidate()
            }
        } onCancel: {
            active.withLock { $0 }?.cancel()
        }
        try Task.checkCancellation()
        return result
    }
}

// Each instance owns one task. URLSession's private serial delegate queue confines all mutable state,
// including access to the output handle until didCompleteWithError resumes the caller.
private nonisolated final class Transfer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let request: DeviceModelRequest
    private let output: FileHandle?
    private let progress: @Sendable (Int64) -> Void
    private let continuation: CheckedContinuation<Data, any Error>
    private var redirects = 0
    private var status: Int?
    private var failureReason: String?
    private var failure: (any Error)?
    private var accepted = false
    private var data = Data()
    private var received: Int64 = 0
    private var reported: Int64 = 0

    init(
        _ request: DeviceModelRequest,
        output: FileHandle?,
        progress: @escaping @Sendable (Int64) -> Void,
        continuation: CheckedContinuation<Data, any Error>
    ) {
        self.request = request
        self.output = output
        self.progress = progress
        self.continuation = continuation
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest proposed: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        redirects += 1
        guard redirects <= 5, let destination = proposed.url, request.allows(destination) else {
            status = response.statusCode
            failureReason = "redirectRejected"
            completionHandler(nil)
            return
        }
        completionHandler(request.request(to: destination))
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        status = (response as? HTTPURLResponse)?.statusCode ?? status
        do {
            guard !accepted else { throw DeviceModelStoreError.transfer }
            try request.validate(response)
            accepted = true
            completionHandler(.allow)
        } catch {
            failure = error
            completionHandler(.cancel)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
        guard accepted, failure == nil, dataTask.state != .canceling else { return }
        guard chunk.count <= request.limit - received else {
            failureReason = "oversizedBody"
            failure = DeviceModelStoreError.integrity
            dataTask.cancel()
            return
        }
        do {
            if let output {
                try output.write(contentsOf: chunk)
            } else {
                data.append(chunk)
            }
            received += Int64(chunk.count)
            if received - reported >= 512 * 1_024 || received == request.limit {
                progress(received)
                reported = received
            }
        } catch {
            failureReason = "write:\(DeviceModelDownloadLog.reason(error))"
            failure = DeviceModelStoreError.storage
            dataTask.cancel()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let http = status.map { String($0) } ?? "none"
        let context = "\(request.logContext) http=\(http) redirects=\(redirects) received=\(received)"
        if let failure {
            let reason = failureReason ?? DeviceModelDownloadLog.reason(failure)
            LogManager.warning("\(context) rejected reason=\(reason) limit=\(request.limit)")
            continuation.resume(throwing: failure)
        } else if (error as? URLError)?.code == .cancelled {
            continuation.resume(throwing: CancellationError())
        } else if error != nil || !accepted || (request.size != nil && received != request.limit) {
            let reason = failureReason ?? error.map(DeviceModelDownloadLog.reason)
                ?? (accepted ? "incomplete" : "noResponse")
            LogManager.warning("\(context) failed reason=\(reason) limit=\(request.limit)")
            continuation.resume(throwing: DeviceModelStoreError.transfer)
        } else {
            if request.size == nil || request.offset > 0 || request.url.pathExtension == "safetensors" {
                LogManager.network("\(context) completed")
            }
            continuation.resume(returning: data)
        }
    }
}
