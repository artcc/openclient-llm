//
//  ManageSkillsUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 21/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Combine
import CryptoKit
import Foundation

@MainActor
protocol ManageSkillsUseCaseProtocol {
    var items: [SkillInfo] { get }
    var isLoading: Bool { get }
    var errorMessage: String? { get }
    var discoveryFailure: IntegrationDiscoveryFailure? { get }
    var scope: String { get }
    var enabled: [SkillInfo] { get }
    var hasPermissions: Bool { get }
    var isCurrent: Bool { get }
    var discovery: Task<Void, Never>? { get }
    var changes: AnyPublisher<Void, Never> { get }
    func isEnabled(_ skill: SkillInfo) -> Bool
    func setEnabled(_ enabled: Bool, for skills: [SkillInfo])
    func loadIfNeeded()
    func refresh(requester: UUID?)
    func withdraw(_ requester: UUID)
    func preview(_ skill: SkillInfo, isAuthorized: () -> Bool) async throws -> String
    func resources(_ skill: SkillInfo, isAuthorized: () -> Bool) async throws -> [String]
    func makeRun(chatID: UUID, authorized: @escaping () -> Bool) -> SkillRun?
}

@MainActor
@Observable
final class ManageSkillsUseCase: ManageSkillsUseCaseProtocol {
    private let events = PassthroughSubject<Void, Never>()
    var changes: AnyPublisher<Void, Never> { events.eraseToAnyPublisher() }

    private(set) var items: [SkillInfo] = []
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    private(set) var discoveryFailure: IntegrationDiscoveryFailure?
    private(set) var scope = ""
    private var grants: [String: UUID] = [:]
    var permissions: [String: UUID] { grants }
    var hasPermissions: Bool { !grants.isEmpty }
    @ObservationIgnored private var keys: [String: String] = [:]
    // Unlike run grants, an explicit enablement survives an incomplete catalog refresh.
    @ObservationIgnored private var enablements: [String: UUID] = [:]
    @ObservationIgnored private var inspected: [String: [String: String]] = [:]
    @ObservationIgnored private(set) var discovery: Task<Void, Never>?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var requesters: Set<UUID?> = []
    @ObservationIgnored private var serverObserver: NSObjectProtocol?
    @ObservationIgnored private var transfers = 0
    private let settings: SkillSettingsProtocol?
    private let injectedRepository: (any SkillsRepositoryProtocol)?

    static func live() -> ManageSkillsUseCase { ManageSkillsUseCase(settings: SettingsManager()) }

    // Views inject the shared instance. Previews and isolated ViewModels never contact a live server by default.
    init(settings: SkillSettingsProtocol? = nil, repository: (any SkillsRepositoryProtocol)? = nil) {
        self.settings = settings
        injectedRepository = repository
        guard settings != nil else { return }
        serverObserver = NotificationCenter.default.addObserver(
            forName: .serverConfigurationDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.invalidateIfNeeded() }
        }
    }

    isolated deinit {
        discovery?.cancel()
        if let serverObserver { NotificationCenter.default.removeObserver(serverObserver) }
    }

    func isEnabled(_ skill: SkillInfo) -> Bool {
        grants[skill.id] != nil && items.contains(skill)
    }

    var enabled: [SkillInfo] { items.filter { grants[$0.id] != nil } }

    func setEnabled(_ enabled: Bool, for skills: [SkillInfo]) {
        guard let settings, isCurrent else { return }
        var preferences = settings.skillPreferences
        let current = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        for skill in skills where skill.isPortable && current[skill.id] == skill {
            guard let key = keys[skill.id], enabled != (grants[skill.id] != nil) else { continue }
            if enabled {
                grants[skill.id] = UUID()
                enablements[key] = UUID()
                preferences[key] = inspected[key] ?? [:]
            } else {
                grants[skill.id] = nil
                enablements[key] = nil
                preferences[key] = nil
            }
        }
        settings.skillPreferences = preferences
        notify()
    }

    var isCurrent: Bool {
        guard let settings, !scope.isEmpty else { return false }
        return scope == settings.getMCPAuthorizationScope()
    }

    func loadIfNeeded() {
        invalidateIfNeeded()
        if isLoading || scope.isEmpty || errorMessage != nil { refresh(requester: nil) }
    }

    func refresh(requester: UUID?) {
        invalidateIfNeeded()
        discoveryFailure = nil
        guard let settings, !settings.getServerBaseURL().isEmpty else {
            errorMessage = String(localized: "Configure a server to load skills.")
            return
        }
        let captured = settings.getMCPAuthorizationScope()
        guard !captured.isEmpty else {
            errorMessage = String(localized: "Skills require access to secure storage.")
            return
        }
        requesters.insert(requester)
        guard !isLoading else { return }
        scope = captured
        isLoading = true
        errorMessage = nil
        let repository = repository(settings, chatID: nil)
        discovery = Task { [weak self, generation] in
            do {
                let result = try await repository.catalog()
                guard !Task.isCancelled, let self, self.generation == generation else { return }
                guard isCurrent else { return invalidateIfNeeded() }
                publish(result, settings: settings)
            } catch {
                guard !Task.isCancelled, let self, self.generation == generation else { return }
                guard isCurrent else { return invalidateIfNeeded() }
                items = []
                grants = [:]
                discoveryFailure = IntegrationDiscoveryFailure(error)
                errorMessage = (error as? SkillHubError)?.localizedDescription
                    ?? String(localized: "Skills could not be loaded. Try again.")
            }
            self?.finishDiscovery()
            self?.notify()
        }
    }

    func withdraw(_ requester: UUID) {
        requesters.remove(requester)
        if requesters.isEmpty && isLoading {
            discovery?.cancel()
            finishDiscovery()
            if items.isEmpty { scope = "" }
        }
    }

    private func finishDiscovery() {
        generation = UUID()
        isLoading = false
        requesters.removeAll()
        discovery = nil
    }

    private func invalidateIfNeeded() {
        guard !scope.isEmpty || errorMessage != nil, !isCurrent else { return }
        discovery?.cancel()
        finishDiscovery()
        scope = ""
        grants = [:]
        items = []
        keys = [:]
        enablements = [:]
        inspected = [:]
        discoveryFailure = nil
        errorMessage = nil
        notify()
    }

    private func publish(_ result: [SkillInfo], settings: SkillSettingsProtocol) {
        let server = MCPToolInfo.normalizedServerURL(settings.getServerBaseURL())
        var updated: [String: String] = [:]
        var enabled: [String: UUID] = [:]
        var preferences = settings.skillPreferences
        for skill in result where skill.isPortable {
            let key = Self.digest([
                server, scope, skill.id, skill.name, skill.version, skill.updatedAt, skill.description, skill.visibility
            ])
            updated[skill.id] = key
            if preferences[key] != nil {
                if enablements[key] == nil { enablements[key] = UUID() }
                enabled[skill.id] = keys[skill.id] == key ? grants[skill.id] ?? UUID() : UUID()
            }
        }
        let valid = Set(updated.values)
        enablements = enablements.filter { valid.contains($0.key) }
        preferences = preferences.filter { valid.contains($0.key) }
        settings.skillPreferences = preferences
        inspected = inspected.filter { valid.contains($0.key) }
        keys = updated
        items = result
        grants = enabled
    }

    private func notify() {
        events.send(())
    }

    private func repository(_ settings: SkillSettingsProtocol, chatID: UUID?) -> any SkillsRepositoryProtocol {
        injectedRepository ?? SkillsRepository(apiClient: APIClient(
            serverBaseURL: settings.getServerBaseURL(), apiKey: settings.getAPIKey(),
            customHeaders: settings.getCustomHeaders(), chatIDHeaderName: settings.getChatIDHeaderName(),
            chatID: chatID
        ))
    }
}

// MARK: - Inspection and activation

extension ManageSkillsUseCase {
    func preview(_ skill: SkillInfo, isAuthorized: () -> Bool = { true }) async throws -> String {
        guard let settings, isCurrent, items.contains(skill), let key = keys[skill.id] else {
            throw SkillHubError.unavailable
        }
        let revision = generation
        let enablement = enablements[key]
        try check(skill, key: key, revision: revision)
        guard isAuthorized() else { throw CancellationError() }
        do {
            let text = try await repository(settings, chatID: nil).preview(name: skill.name)
            try check(skill, key: key, revision: revision)
            guard isAuthorized() else { throw CancellationError() }
            try verify(text, path: "SKILL.md", skill: skill)
            return text
        } catch SkillHubError.accessDenied {
            revokeIfUnchanged(skill, key: key, enablement: enablement)
            throw SkillHubError.accessDenied
        }
    }

    func resources(_ skill: SkillInfo, isAuthorized: () -> Bool = { true }) async throws -> [String] {
        guard let settings else { throw SkillHubError.unavailable }
        return try await package(
            skill, source: repository(settings, chatID: nil), grant: nil, isAuthorized: isAuthorized
        ).paths
    }

    func makeRun(chatID: UUID, authorized: @escaping () -> Bool) -> SkillRun? {
        SkillRun(catalog: self, chatID: chatID, authorized: authorized)
    }

    func chatRepository(for chatID: UUID) -> (any SkillsRepositoryProtocol)? {
        guard let settings, isCurrent else { return nil }
        return repository(settings, chatID: chatID)
    }

    func package(
        _ skill: SkillInfo, source: any SkillsRepositoryProtocol, grant: UUID?,
        isAuthorized: () -> Bool = { true }
    ) async throws -> SkillArchive {
        guard let key = keys[skill.id], transfers < 4 else { throw SkillHubError.unavailable }
        let revision = generation
        let enablement = enablements[key]
        func validate() throws {
            try check(skill, key: key, revision: revision, grant: grant)
            guard isAuthorized() else { throw CancellationError() }
        }
        func confirmRevision() async throws {
            let current = try await source.detail(name: skill.name)
            guard current == skill else {
                revokeIfUnchanged(skill, key: key, enablement: enablement)
                throw SkillHubError.unavailable
            }
            try validate()
        }
        try validate()
        transfers += 1
        defer { transfers -= 1 }
        do {
            try await confirmRevision()
            let data = try await source.archive(name: skill.name)
            try validate()
            // Hub archive requests have no version parameter. Detect replacement during transfer.
            try await confirmRevision()
            let archive = try await Self.open(data, name: skill.name)
            try validate()
            try verify(archive.instructions, path: "SKILL.md", skill: skill)
            try verify(archive.paths.sorted().joined(separator: "\u{0}"), path: "", skill: skill)
            return archive
        } catch SkillHubError.accessDenied {
            revokeIfUnchanged(skill, key: key, enablement: enablement)
            throw SkillHubError.accessDenied
        }
    }

    private func revokeIfUnchanged(_ skill: SkillInfo, key: String, enablement: UUID?) {
        guard isCurrent, keys[skill.id] == key, enablements[key] == enablement else { return }
        revoke(skill)
    }

    private func check(_ skill: SkillInfo, key: String, revision: UUID, grant: UUID? = nil) throws {
        try Task.checkCancellation()
        guard isCurrent, generation == revision, keys[skill.id] == key, items.contains(skill),
              grant == nil || grants[skill.id] == grant else { throw SkillHubError.unavailable }
    }

    // Fingerprint resources as they are read, without expanding unrelated entries.
    func verify(_ text: String, path: String, skill: SkillInfo) throws {
        guard let settings, let key = keys[skill.id], isCurrent, items.contains(skill) else {
            throw SkillHubError.unavailable
        }
        let file = Self.digest([path])
        let digest = Self.digest([text])
        var fingerprints = inspected[key] ?? settings.skillPreferences[key] ?? [:]
        if let previous = fingerprints[file], previous != digest {
            revoke(skill)
            throw SkillHubError.invalidResponse
        }
        if fingerprints[file] == nil {
            fingerprints[file] = digest
            inspected[key] = fingerprints
            if isEnabled(skill) { settings.skillPreferences[key] = fingerprints }
        }
    }

    private func revoke(_ skill: SkillInfo) {
        if let key = keys.removeValue(forKey: skill.id) {
            enablements[key] = nil
            inspected[key] = nil
            settings?.skillPreferences[key] = nil
        }
        grants[skill.id] = nil
        items.removeAll { $0.id == skill.id }
        discoveryFailure = nil
        errorMessage = String(localized: "A skill changed or became unavailable. Refresh and review it before use.")
        notify()
    }

    @concurrent
    private static func open(_ data: Data, name: String) async throws -> SkillArchive {
        try Task.checkCancellation()
        return try SkillArchive(data: data, name: name)
    }

    private static func digest(_ fields: [String?]) -> String {
        let bytes = fields.map { $0.map { Data($0.utf8).base64EncodedString() } ?? "-" }.joined(separator: ":")
        return Data(SHA256.hash(data: Data(bytes.utf8))).base64EncodedString()
    }
}
