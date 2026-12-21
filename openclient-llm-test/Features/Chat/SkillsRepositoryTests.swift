//
//  SkillsRepositoryTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 21/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Synchronization
import XCTest
@testable import openclient_llm

@MainActor
final class SkillsRepositoryTests: XCTestCase {
    func test_catalog_paginatedPrivateAndExternalEntries_preservesScopeAndMapsOnlyManagedLinks() async throws {
        let sut = makeRepository(chatID: UUID(), headers: [.init(name: "X-Tenant", value: "test")]) { request in
            let url = try XCTUnwrap(request.url)
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(url.path, "/gateway/v1/skill-hub/skills")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fixture")
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Tenant"), "test")
            XCTAssertNil(request.value(forHTTPHeaderField: "X-Chat-ID"))
            XCTAssertNil(request.httpBody)
            XCTAssertEqual(request.value(forHTTPHeaderField: "Cache-Control"), "no-store")
            switch url.query {
            case "offset=0&limit=100":
                return .json("""
                    {"skills":[\(managedSkillJSON)],"count":3,"next_offset":1}
                    """)
            case "offset=1&limit=100":
                return .json("""
                    {"skills":[
                        {"id":"two","name":"external","source":{"source":"github","repo":"example/repo"}},
                        {"id":"three","name":"legacy","download_url":"https://external.invalid/legacy.zip"}
                    ],"count":3,"next_offset":null}
                    """)
            default:
                throw URLError(.badURL)
            }
        }

        let skills = try await sut.catalog()

        XCTAssertEqual(skills, [
            SkillInfo(
                id: "one", name: "read-me", description: "Check details", version: "2.0.0",
                updatedAt: "2026-12-21T00:00:00Z", visibility: "private"
            ),
            SkillInfo(id: "two", name: "external", isPortable: false),
            SkillInfo(id: "three", name: "legacy", isPortable: false)
        ])
    }

    func test_catalog_emptyResult_returnsEmptyList() async throws {
        let sut = makeRepository { _ in .json(emptyPageJSON) }
        let skills = try await sut.catalog()
        XCTAssertTrue(skills.isEmpty)
    }

    func test_catalog_malformedOrIncompletePage_rejectsInsteadOfPublishingPartialResults() async {
        let entry = #"{"id":"one","name":"read-me"}"#
        let pages = [
            "not JSON",
            #"{"skills":[],"count":0}"#,
            #"{"skills":[{"name":"orphan"}],"count":1,"next_offset":null}"#,
            #"{"skills":[{"id":" ","name":"orphan"}],"count":1,"next_offset":null}"#,
            #"{"skills":[],"count":-1,"next_offset":null}"#,
            #"{"skills":[\#(entry)],"count":2,"next_offset":null}"#,
            #"{"skills":[\#(entry)],"count":2,"next_offset":0}"#,
            #"{"skills":[\#(entry)],"count":3,"next_offset":2}"#,
            #"{"skills":[\#(entry)],"count":2,"next_offset":9223372036854775807}"#,
            #"{"skills":[\#(entry)],"count":9223372036854775808,"next_offset":1}"#
        ]
        for page in pages {
            let sut = makeRepository { _ in .json(page) }
            await assertError(.invalidResponse) { _ = try await sut.catalog() }
        }
    }

    func test_catalog_secondPageConflictingIdentityOrChangedTotal_rejectsWholeCatalog() async {
        for second in [
            #"{"skills":[{"id":"one","name":"other"}],"count":2,"next_offset":null}"#,
            #"{"skills":[{"id":"two","name":"read-me"}],"count":2,"next_offset":null}"#,
            #"{"skills":[],"count":1,"next_offset":null}"#
        ] {
            let sut = makeRepository { request in
                if request.url?.query == "offset=0&limit=100" {
                    return .json(#"{"skills":[{"id":"one","name":"read-me"}],"count":2,"next_offset":1}"#)
                }
                return .json(second)
            }
            await assertError(.invalidResponse) { _ = try await sut.catalog() }
        }
    }

    func test_catalog_tooManyRecordsOrPages_stopsBeforeFollowingCursor() async {
        for total in [2_001, 21] {
            let sut = makeRepository { request in
                let url = try XCTUnwrap(request.url)
                let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
                let value = try XCTUnwrap(items?.first { $0.name == "offset" }?.value)
                let offset = try XCTUnwrap(Int(value))
                XCTAssertLessThan(offset, total == 21 ? 20 : 1)
                let skill = #"{"id":"\#(offset)","name":"item-\#(offset)"}"#
                return .json(#"{"skills":[\#(skill)],"count":\#(total),"next_offset":\#(offset + 1)}"#)
            }
            await assertError(.invalidResponse) { _ = try await sut.catalog() }
        }
    }

    func test_catalog_missingRouteAndDeniedAccess_distinguishesAvailability() async {
        for status in [401, 403, 404, 405] {
            let sut = makeRepository { _ in .response(status: status, chunks: [Data("private body".utf8)]) }
            await assertError(status == 401 || status == 403 ? .accessDenied : .unavailable) {
                _ = try await sut.catalog()
            }
        }
    }

    func test_catalog_transientFailureOnSecondPage_propagatesTypedError() async {
        let sut = makeRepository { request in
            if request.url?.query == "offset=0&limit=100" {
                return .json(#"{"skills":[{"id":"one","name":"read-me"}],"count":2,"next_offset":1}"#)
            }
            return .response(status: 503, chunks: [Data("private body".utf8)])
        }
        do {
            _ = try await sut.catalog()
            XCTFail("Expected failure for the incomplete catalog")
        } catch {
            XCTAssertEqual(error as? APIError, .httpError(statusCode: 503))
        }
    }

    func test_detail_hiddenOrRenamedSkill_rejectsReplacement() async {
        let missing = makeRepository { _ in .response(status: 404, chunks: []) }
        await assertError(.accessDenied) { _ = try await missing.detail(name: "read-me") }
        let other = makeRepository { _ in .json(managedSkillJSON) }
        await assertError(.accessDenied) { _ = try await other.detail(name: "different") }
    }

    func test_detail_invalidPortableNames_rejectsBeforeTransport() async {
        let sut = makeRepository { _ in
            XCTFail("An invalid name must never reach the server")
            throw URLError(.badURL)
        }
        for name in ["", "A", "á", "x/y", "../x", "%2f", "x?", "a--b", "x-", "-x", String(repeating: "a", count: 65)] {
            await assertError(.invalidResponse) { _ = try await sut.detail(name: name) }
        }
    }

    func test_previewAndActivation_capturedChatID_usesLocalRoutesAndScopesAutomaticHeader() async throws {
        let chatID = UUID()
        let text = "---\nname: read-me\ndescription: Check details\n---\nBody\n"
        let zip = try XCTUnwrap(Data(base64Encoded:
            "UEsDBBQAAAAAAAAAIQBGMaqRNgAAADYAAAAIAAAAU0tJTEwubWQtLS0KbmFtZTogcmVhZC1tZQpkZXNj" +
            "cmlwdGlvbjogQ2hlY2sgZGV0YWlscwotLS0KQm9keQpQSwECFAAUAAAAAAAAACEARjGqkTYAAAA2AAAA" +
            "CAAAAAAAAAAAAAAAAAAAAAAAU0tJTEwubWRQSwUGAAAAAAEAAQA2AAAAXAAAAAAA"
        ))
        let sut = makeRepository(chatID: chatID) { request in
            let url = try XCTUnwrap(request.url)
            let header = request.value(forHTTPHeaderField: "X-Chat-ID")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fixture")
            XCTAssertNil(url.query)
            switch url.path {
            case "/gateway/v1/skill-hub/skills/read-me":
                XCTAssertEqual(header, chatID.uuidString)
                return .json(managedSkillJSON)
            case "/gateway/v1/skill-hub/skills/read-me/content":
                XCTAssertNil(header)
                return .response(mime: "text/markdown; charset=utf-8", chunks: [Data(text.utf8)])
            case "/gateway/v1/skill-hub/skills/read-me/archive":
                XCTAssertEqual(header, chatID.uuidString)
                return .response(mime: "application/zip", chunks: [zip.prefix(4), zip.dropFirst(4)])
            default:
                throw URLError(.badURL)
            }
        }

        let skill = try await sut.detail(name: "read-me")
        let preview = try await sut.preview(name: skill.name)
        let archive = try await sut.archive(name: skill.name)

        XCTAssertEqual(skill.id, "one")
        XCTAssertTrue(skill.isPortable)
        XCTAssertEqual(preview, text)
        XCTAssertEqual(archive, zip)
    }

    func test_preview_wrongRepresentationOrInvalidText_failsClosed() async {
        for reply in [
            HubReply.response(mime: "text/html", chunks: [Data("error".utf8)]),
            .response(mime: "text/markdown", chunks: [Data([0xFF])]),
            .response(mime: "text/markdown", chunks: [Data(" \n".utf8)]),
            .response(status: 206, mime: "text/markdown", chunks: [Data("partial".utf8)])
        ] {
            let sut = makeRepository { _ in reply }
            await assertError(.invalidResponse) { _ = try await sut.preview(name: "read-me") }
        }
    }

    func test_archive_wrongSignatureOrOversizedBody_rejectsDeclaredAndStreamedExcess() async {
        let prefix = Data([0x50, 0x4B, 0x03, 0x04])
        for reply in [
            HubReply.response(mime: "application/zip", chunks: [Data("error".utf8)]),
            .response(mime: "text/html", chunks: [prefix]),
            .response(mime: "application/zip", length: 4_194_305, chunks: [prefix]),
            .response(mime: "application/zip", chunks: [prefix, Data(count: 4_194_304)])
        ] {
            let sut = makeRepository { _ in reply }
            await assertError(.invalidResponse) { _ = try await sut.archive(name: "read-me") }
        }
    }

    func test_catalog_redirectWithoutCustomHeaders_followsOnlySameOrigin() async throws {
        for external in [true, false] {
            let sut = makeRepository { request in
                let url = try XCTUnwrap(request.url)
                if url.path == "/final" {
                    XCTAssertFalse(external)
                    XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fixture")
                    return .json(emptyPageJSON)
                }
                var destination = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
                if external { destination.port = 8443 }
                destination.path = "/final"
                return .redirect(try XCTUnwrap(destination.url))
            }
            if external {
                await assertError(.invalidResponse) { _ = try await sut.catalog() }
            } else {
                let skills = try await sut.catalog()
                XCTAssertTrue(skills.isEmpty)
            }
        }
    }

    func test_catalog_cancelledBeforeDispatch_doesNotIssueRequest() async {
        let sut = makeRepository { _ in
            XCTFail("Cancelled work must not reach the server")
            return .json(emptyPageJSON)
        }
        let task = Task { try await sut.catalog() }
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
    }

    // MARK: - Private

    private func makeRepository(
        chatID: UUID? = nil,
        headers: [ServerHTTPHeader] = [],
        handler: @escaping HubURLProtocol.Handler
    ) -> SkillsRepository {
        let host = "\(UUID().uuidString.lowercased()).invalid"
        HubURLProtocol.handlers.withLock { $0[host] = handler }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [HubURLProtocol.self]
        let session = URLSession(configuration: configuration)
        addTeardownBlock {
            session.invalidateAndCancel()
            HubURLProtocol.handlers.withLock { $0[host] = nil }
        }
        return SkillsRepository(apiClient: APIClient(
            session: session, serverBaseURL: "https://\(host)/gateway/v1/", apiKey: "fixture",
            customHeaders: headers, chatIDHeaderName: "X-Chat-ID", chatID: chatID
        ))
    }

    private func assertError(
        _ expected: SkillHubError,
        file: StaticString = #filePath,
        line: UInt = #line,
        operation: () async throws -> Void
    ) async {
        do {
            try await operation()
            XCTFail("Expected Skills Hub error", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? SkillHubError, expected, file: file, line: line)
        }
    }
}

private let emptyPageJSON = #"{"skills":[],"count":0,"next_offset":null}"#
private let managedSkillJSON = """
    {"id":"one","name":"read-me","description":"Check details","version":"2.0.0",
     "visibility":"private","updated_at":"2026-12-21T00:00:00Z","source":{"source":"archive"},
     "download_url":"https://proxy.invalid/skill-hub/skills/read-me/archive",
     "content_url":"https://proxy.invalid/skill-hub/skills/read-me/content"}
    """

private enum HubReply: Sendable {
    case response(status: Int = 200, mime: String = "application/json", length: Int? = nil, chunks: [Data])
    case redirect(URL)

    static func json(_ string: String) -> Self {
        .response(chunks: [Data(string.utf8)])
    }
}

private final class HubURLProtocol: URLProtocol {
    typealias Handler = @Sendable (URLRequest) throws -> HubReply
    static let handlers = Mutex<[String: Handler]>([:])

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        do {
            let url = try XCTUnwrap(request.url)
            let host = try XCTUnwrap(url.host)
            let handler = try XCTUnwrap(Self.handlers.withLock { $0[host] })
            switch try handler(request) {
            case .response(let status, let mime, let length, let chunks):
                var headers = ["Content-Type": mime]
                if let length { headers["Content-Length"] = String(length) }
                let response = try XCTUnwrap(HTTPURLResponse(
                    url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers
                ))
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .allowed)
                for chunk in chunks { client?.urlProtocol(self, didLoad: chunk) }
            case .redirect(let destination):
                let response = try XCTUnwrap(HTTPURLResponse(
                    url: url, statusCode: 307, httpVersion: "HTTP/1.1",
                    headerFields: ["Location": destination.absoluteString]
                ))
                var redirected = request
                redirected.url = destination
                client?.urlProtocol(self, wasRedirectedTo: redirected, redirectResponse: response)
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            }
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }
}
