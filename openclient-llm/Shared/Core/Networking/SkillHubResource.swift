//
//  SkillHubResource.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 21/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation
import Synchronization

extension APIClient {
    nonisolated func skillHubJSON<T: Decodable & Sendable>(_ resource: SkillHubResource) async throws -> T {
        let data = try await skillHubRequest(resource)
        try Task.checkCancellation()
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw SkillHubError.invalidResponse
        }
    }
}

nonisolated enum SkillHubError: Error, LocalizedError, Sendable, Equatable {
    case unavailable
    case accessDenied
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .unavailable:
            String(localized: "The requested Skills Hub resource is unavailable.")
        case .accessDenied:
            String(localized: "Access to Skills Hub was denied.")
        case .invalidResponse:
            String(localized: "Skills Hub returned an invalid response.")
        }
    }
}

nonisolated enum SkillHubResource: Sendable {
    case catalog(offset: Int)
    case detail(String)
    case preview(String)
    case archive(String)

    static let pageSize = 100

    var queryItems: [URLQueryItem]? {
        guard case .catalog(let offset) = self else { return nil }
        return [
            URLQueryItem(name: "offset", value: String(offset)),
            URLQueryItem(name: "limit", value: String(Self.pageSize))
        ]
    }

    var includesChatID: Bool {
        switch self {
        case .catalog, .preview: false
        case .detail, .archive: true
        }
    }

    fileprivate var byteLimit: Int {
        switch self {
        case .catalog: 1_024 * 1_024
        case .detail: 128 * 1_024
        case .preview: 512 * 1_024
        case .archive: 4 * 1_024 * 1_024
        }
    }

    private var mimeType: String {
        switch self {
        case .catalog, .detail: "application/json"
        case .preview: "text/markdown"
        case .archive: "application/zip"
        }
    }

    static func isPortableName(_ name: String) -> Bool {
        (1...64).contains(name.utf8.count) && name.wholeMatch(of: /[a-z0-9]+(?:-[a-z0-9]+)*/) != nil
    }

    func prepare(_ request: inout URLRequest) throws {
        guard var url = request.url, let host = url.host, !host.isEmpty,
              let scheme = url.scheme?.lowercased(), ["https", "http"].contains(scheme),
              url.user == nil, url.password == nil, url.fragment == nil else { throw APIError.invalidURL }
        switch self {
        case .catalog(let offset):
            guard offset >= 0 else { throw SkillHubError.invalidResponse }
        case .detail(let name), .preview(let name), .archive(let name):
            guard Self.isPortableName(name) else { throw SkillHubError.invalidResponse }
            url = url.appending(component: name)
            if case .preview = self { url = url.appending(component: "content") }
            if case .archive = self { url = url.appending(component: "archive") }
        }
        request.url = url
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.httpShouldHandleCookies = false
        if request.value(forHTTPHeaderField: "Cache-Control") == nil {
            request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        }
        if request.value(forHTTPHeaderField: "Accept-Encoding") == nil {
            request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        }
        if request.value(forHTTPHeaderField: "Accept") == nil {
            request.setValue(mimeType, forHTTPHeaderField: "Accept")
        }
    }

    func fetch(_ request: URLRequest, configuration: URLSessionConfiguration) async throws -> Data {
        let isolated = URLSessionConfiguration.ephemeral
        isolated.protocolClasses = configuration.protocolClasses
        isolated.urlCache = nil
        isolated.httpCookieStorage = nil
        isolated.httpShouldSetCookies = false
        isolated.urlCredentialStorage = nil
        isolated.timeoutIntervalForResource = 90
        let active = Mutex<URLSessionTask?>(nil)
        let data: Data = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let delegate = SkillHubTransfer(resource: self, continuation: continuation)
                let session = URLSession(configuration: isolated, delegate: delegate, delegateQueue: nil)
                let task = session.dataTask(with: request)
                active.withLock { $0 = task }
                if Task.isCancelled { task.cancel() } else { task.resume() }
                session.finishTasksAndInvalidate()
            }
        } onCancel: {
            active.withLock { $0 }?.cancel()
        }
        try Task.checkCancellation()
        return data
    }

    fileprivate func validate(_ response: URLResponse, origin: URL?) throws -> HTTPURLResponse {
        guard let http = response as? HTTPURLResponse,
              ServerRequestRedirectDelegate.hasSameOrigin(origin, http.url) else {
            throw SkillHubError.invalidResponse
        }
        try validateStatus(http.statusCode)
        guard http.mimeType?.lowercased() == mimeType,
              http.value(forHTTPHeaderField: "Content-Range") == nil,
              http.expectedContentLength <= byteLimit else { throw SkillHubError.invalidResponse }
        return http
    }

    private func validateStatus(_ status: Int) throws {
        switch status {
        case 200: break
        case 401, 403: throw SkillHubError.accessDenied
        case 404, 410:
            // LiteLLM also returns 404 when a previously visible skill is no longer granted.
            if case .catalog = self { throw SkillHubError.unavailable }
            throw SkillHubError.accessDenied
        case 405, 501: throw SkillHubError.unavailable
        case 429: throw APIError.rateLimited
        case 201...399: throw SkillHubError.invalidResponse
        default: throw APIError.httpError(statusCode: status)
        }
    }
}

// Each session runs a single transfer. Its serial delegate queue owns all mutable state until completion.
private nonisolated final class SkillHubTransfer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let resource: SkillHubResource
    private let continuation: CheckedContinuation<Data, any Error>
    private var redirects = 0
    private var response: HTTPURLResponse?
    private var failure: (any Error)?
    private var data = Data()

    init(resource: SkillHubResource, continuation: CheckedContinuation<Data, any Error>) {
        self.resource = resource
        self.continuation = continuation
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        redirects += 1
        guard redirects <= 5, var original = task.originalRequest, let destination = request.url,
              destination.user == nil, destination.password == nil,
              ServerRequestRedirectDelegate.hasSameOrigin(original.url, destination) else {
            failure = SkillHubError.invalidResponse
            completionHandler(nil)
            return
        }
        original.url = destination
        completionHandler(original)
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        do {
            guard self.response == nil, failure == nil else { throw SkillHubError.invalidResponse }
            self.response = try resource.validate(response, origin: dataTask.originalRequest?.url)
            completionHandler(.allow)
        } catch {
            failure = error
            completionHandler(.cancel)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
        guard response != nil, failure == nil, dataTask.state != .canceling else { return }
        guard chunk.count <= resource.byteLimit - data.count else {
            failure = SkillHubError.invalidResponse
            dataTask.cancel()
            return
        }
        data.append(chunk)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        if let failure {
            continuation.resume(throwing: failure)
        } else if let error {
            continuation.resume(throwing: URLError((error as? URLError)?.code ?? .unknown))
        } else if let response, !data.isEmpty, isComplete(response) {
            continuation.resume(returning: data)
        } else {
            continuation.resume(throwing: SkillHubError.invalidResponse)
        }
    }

    private func isComplete(_ response: HTTPURLResponse) -> Bool {
        // URLSession delivers decoded bytes; Content-Length can refer to compressed bytes.
        let encoding = response.value(forHTTPHeaderField: "Content-Encoding")?.lowercased() ?? "identity"
        return encoding != "identity" || response.expectedContentLength < 0
            || response.expectedContentLength == data.count
    }
}
