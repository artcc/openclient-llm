//
//  DeviceModelStore.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation
import os

nonisolated enum DeviceModelTransferContext {
    @TaskLocal static var id: UUID?
}

actor DeviceModelStore {
    static let shared = DeviceModelStore()

    private struct Prepared {
        let plan: DeviceModelPlan
        let assets: [String: Data]
    }

    private struct Job {
        let id: UUID
        let cancel: @Sendable () -> Void
        let reservation = OSAllocatedUnfairLock(initialState: Int64.zero)
    }

    struct Verified: Equatable, Sendable {
        let receipt: DeviceModelDisk.Receipt
        let snapshot: [String: DeviceModelDisk.Stamp]
        let context: DeviceModelContext?
        var supportsArchitecture: Bool?
        var supportsTools: Bool?
    }

    private let disk: DeviceModelDisk
    private let transport: any DeviceModelTransport
    private let availableBytes: @Sendable (URL) throws -> Int64
    private var prepared: [URL: Prepared] = [:]
    private var verified: [URL: Verified] = [:]
    private var publishedBy: [URL: UUID] = [:]
    private var jobs: [String: Job] = [:]
    private var lastRecoverySummary: String?

    init(
        root: URL = URL.applicationSupportDirectory.appending(component: "DeviceModels", directoryHint: .isDirectory),
        transport: any DeviceModelTransport = DeviceModelHub(),
        availableBytes: @escaping @Sendable (URL) throws -> Int64 = DeviceModelDisk.availableBytes
    ) {
        disk = DeviceModelDisk(root: root)
        self.transport = transport
        self.availableBytes = availableBytes
    }

    func prepare(_ offer: DeviceModelOffer) async throws -> DeviceModelPlan {
        try await perform(offer) { store in
            // A failed preparation exposes the confirmed discard action even when the Hub is offline.
            let folder = store.disk.repository(offer)
            if FileManager.default.fileExists(atPath: folder.path) { _ = try store.disk.state(in: folder) }
            let key = store.disk.directory(offer)
            if let cached = store.prepared[key], cached.plan.offer == offer {
                LogManager.debug("Model details cache hit release=\(DeviceModelDownloadLog.release(offer))")
                return cached.plan
            }
            let request = try DeviceModelRequest(offer: offer)
            let metadata = try await store.transport.fetch(request, to: nil) { _ in }
            try Task.checkCancellation()
            var plan = try DeviceModelPlan(offer: offer, metadata: metadata)
            let names = ["config.json", "tokenizer_config.json", DeviceModelPlan.indexName]
            var assets: [String: Data] = [:]
            for file in plan.files where names.contains(file.name) {
                let request = try DeviceModelRequest(offer: offer, file: file)
                let data = try await store.transport.fetch(request, to: nil) { _ in }
                try Task.checkCancellation()
                if let context = try await DeviceModelVerifier.verifyMetadata(data, file: file, plan: plan) {
                    plan.context = context
                }
                try Task.checkCancellation()
                assets[file.name] = data
            }
            if store.prepared.count >= 8 {
                // Reclaim configuration buffers without invalidating plans awaiting confirmation.
                store.prepared = store.prepared.mapValues { Prepared(plan: $0.plan, assets: [:]) }
            }
            store.prepared[key] = Prepared(plan: plan, assets: assets)
            return plan
        }
    }

    func install(
        _ plan: DeviceModelPlan,
        progress: @escaping @Sendable (Int64) -> Void
    ) async throws -> DeviceModelInstallation {
        try await perform(plan.offer) { store in
            try await store.transfer(plan, progress: progress)
        }
    }

    func discardPartial(_ offer: DeviceModelOffer) async throws {
        try checkIdle(offer)
        let directory = disk.directory(offer)
        prepared[directory] = nil
        let folder = disk.repository(offer)
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        // A missing receipt cannot prove that a previously verified revision is no longer in use.
        let protected = verified.values.contains { $0.receipt.plan.offer.repoID == offer.repoID }
        guard var state = try disk.stateForDiscard(offer, protectingInstallation: protected) else { return }
        if state.partial?.offer.commit == offer.commit {
            state.partial = nil
        } else if let id = DeviceModelTransferContext.id, publishedBy[directory] == id,
                  state.installed?.plan.offer.commit == offer.commit {
            // Explicit discard can race the atomic publish. A pause never enters this path.
            LogManager.info("Discard caught published model release=\(DeviceModelDownloadLog.release(offer))")
            state.installed = nil
        } else {
            return
        }
        try disk.publish(state, in: folder)
        publishedBy[directory] = nil
        verified[directory] = nil
        try disk.reconcile(state, in: folder)
    }

    func remove(_ installation: DeviceModelInstallation) async throws {
        let offer = installation.plan.offer
        try checkIdle(offer)
        let folder = disk.repository(offer)
        var state = try disk.state(in: folder)
        guard state.installed?.plan == installation.plan, disk.directory(offer) == installation.directory else {
            throw DeviceModelStoreError.invalidMetadata
        }
        state.installed = nil
        try disk.publish(state, in: folder)
        publishedBy[installation.directory] = nil
        try disk.reconcile(state, in: folder)
        prepared = prepared.filter { $0.value.plan.offer.repoID != offer.repoID }
        verified[installation.directory] = nil
    }

    func reset() async throws {
        for job in jobs.values { job.cancel() }
        jobs.removeAll()
        prepared.removeAll()
        verified.removeAll()
        publishedBy.removeAll()
        lastRecoverySummary = nil
        try disk.reset()
    }

    func verifiedInstallation(at directory: URL) throws -> Verified {
        try Task.checkCancellation()
        let location = directory.standardizedFileURL
        guard let cached = verified.first(where: { $0.key.standardizedFileURL == location })?.value,
              let receipt = try disk.state(in: disk.repository(cached.receipt.plan.offer)).installed,
              receipt.plan.hasTrustedSource, receipt == cached.receipt, try isIntact(receipt),
              let result = verified[disk.directory(receipt.plan.offer)], result.supportsArchitecture == true else {
            throw DeviceModelStoreError.integrity
        }
        return result
    }

    func inventory() async throws -> DeviceModelInventory {
        var installed: [DeviceModelInstallation] = []
        var partials: [DeviceModelPlan] = []
        var invalidRecords = 0
        var integrityFailures = 0
        for folder in try disk.repositories() {
            try Task.checkCancellation()
            do {
                var state = try disk.state(in: folder)
                if let receipt = state.installed {
                    if try isIntact(receipt) {
                        installed.append(installation(receipt.plan))
                    } else {
                        // Keep intact files for an explicit repair, never select a broken installation.
                        publishedBy[disk.directory(receipt.plan.offer)] = nil
                        state.installed = nil
                        if state.partial == nil { state.partial = receipt.plan }
                        try disk.publish(state, in: folder)
                        let release = DeviceModelDownloadLog.release(receipt.plan.offer)
                        LogManager.warning("Removed damaged model from installed inventory release=\(release)")
                    }
                }
                if let partial = state.partial {
                    if jobs[partial.offer.repoID] == nil { _ = try disk.partialSizes(partial) }
                    partials.append(partial)
                }
                try disk.reconcile(state, in: folder)
            } catch DeviceModelStoreError.invalidMetadata {
                // A malformed local record cannot provide paths or suppress unrelated installations.
                invalidRecords += 1
            } catch DeviceModelStoreError.integrity {
                integrityFailures += 1
            }
        }
        logRecovery(partials, invalidRecords: invalidRecords, integrityFailures: integrityFailures)
        // Re-evaluate the installed architecture against this app's MLX version, never against the network.
        for index in installed.indices {
            let supported = try await supportsArchitecture(installed[index])
            installed[index].supportsArchitecture = supported
            if !supported { installed[index].supportsTools = false }
        }
        return try disk.inventory(installed: installed, partials: partials)
    }
}

// MARK: - Transfer lifetime

private extension DeviceModelStore {
    func checkIdle(_ offer: DeviceModelOffer) throws {
        try Task.checkCancellation()
        guard offer.hasValidFormat else { throw DeviceModelStoreError.invalidMetadata }
        guard jobs[offer.repoID] == nil else { throw DeviceModelStoreError.busy }
    }

    func perform<Value: Sendable>(
        _ offer: DeviceModelOffer,
        operation: @escaping @Sendable (isolated DeviceModelStore) async throws -> Value
    ) async throws -> Value {
        try checkIdle(offer)
        guard offer.isTrusted else { throw DeviceModelStoreError.invalidMetadata }
        let id = UUID()
        let task = Task {
            try Task.checkCancellation()
            return try await operation(self)
        }
        jobs[offer.repoID] = Job(id: id, cancel: { task.cancel() })
        defer {
            if jobs[offer.repoID]?.id == id { jobs[offer.repoID] = nil }
        }
        do {
            let result = try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                task.cancel()
            }
            guard jobs[offer.repoID]?.id == id else { throw CancellationError() }
            return result
        } catch {
            if task.isCancelled || error is CancellationError { throw CancellationError() }
            if let failure = error as? DeviceModelStoreError { throw failure }
            let reason = DeviceModelDownloadLog.reason(error)
            LogManager.error("Model storage failure release=\(DeviceModelDownloadLog.release(offer)) reason=\(reason)")
            throw DeviceModelStoreError.storage
        }
    }

    func transfer(
        _ plan: DeviceModelPlan,
        progress: @escaping @Sendable (Int64) -> Void
    ) async throws -> DeviceModelInstallation {
        try Task.checkCancellation()
        try plan.validate()
        let offer = plan.offer
        let folder = disk.repository(offer)
        let directory = disk.directory(offer)
        try disk.createRepository(offer)
        var state = try disk.state(in: folder)
        if let current = state.installed, current.plan.offer.commit == offer.commit {
            guard current.plan == plan, try isIntact(current) else { throw DeviceModelStoreError.integrity }
            guard try await supportsArchitecture(installation(plan)) else { throw DeviceModelStoreError.unsupported }
            return installation(current.plan)
        }
        // The manager only starts fresh installs. Reject a stale request rather than replacing another revision.
        if DeviceModelTransferContext.id != nil, state.installed != nil {
            throw DeviceModelStoreError.differentRevision
        }
        if let partial = state.partial, partial != plan { throw DeviceModelStoreError.differentRevision }
        guard state.partial == plan || prepared[directory]?.plan == plan else {
            throw DeviceModelStoreError.invalidMetadata
        }
        let sizes = try disk.partialSizes(plan)
        let completed = sizes.values.reduce(0, +)
        let release = DeviceModelDownloadLog.release(offer)
        // Publication only replaces a small manifest; the weights never need a second copy.
        let reserved = jobs.values.reduce(Int64.zero) { $0 + $1.reservation.withLock { $0 } }
        let required = reserved + plan.totalBytes - completed + 64 * 1_024 * 1_024
        let available = try availableBytes(folder)
        guard available >= required else {
            LogManager.warning("Model storage shortfall release=\(release) required=\(required) available=\(available)")
            throw DeviceModelStoreError.insufficientSpace
        }
        state.partial = plan
        try disk.publish(state, in: folder)
        LogManager.info("Model transfer release=\(release) staged=\(completed) total=\(plan.totalBytes)")
        try await transferFiles(plan, sizes: sizes, progress: progress)
        return try publish(plan, replacing: state.installed)
    }

    func transferFiles(
        _ plan: DeviceModelPlan, sizes: [String: Int64],
        progress: @escaping @Sendable (Int64) -> Void
    ) async throws {
        let offer = plan.offer
        var completed = sizes.values.reduce(0, +)
        guard let reservation = jobs[offer.repoID]?.reservation else { throw CancellationError() }
        reservation.withLock { [completed] in $0 = plan.totalBytes - completed }
        progress(completed)
        guard let config = plan.files.first(where: { $0.name == "config.json" }) else {
            throw DeviceModelStoreError.invalidMetadata
        }
        for file in [config] + plan.files.filter({ $0 != config }) {
            try Task.checkCancellation()
            let offset = sizes[file.name] ?? 0
            if offset < file.size {
                let base = completed
                try await download(file, offer: offer, offset: offset) { received in
                    // The volume's free space already excludes bytes written by the transport.
                    reservation.withLock { $0 = plan.totalBytes - base - received }
                    if received < file.size - offset { progress(base + received) }
                }
                try Task.checkCancellation()
                completed += file.size - offset
                reservation.withLock { [completed] in $0 = plan.totalBytes - completed }
                progress(completed)
            }
            if file == config {
                // A resumed plan may have been prepared by a different version of the app.
                let url = disk.directory(offer).appending(component: file.name)
                do {
                    try await DeviceModelVerifier.verifyMetadata(Data(contentsOf: url), file: file, plan: plan)
                } catch DeviceModelStoreError.integrity {
                    try Task.checkCancellation()
                    try FileManager.default.removeItem(at: url)
                    throw DeviceModelStoreError.integrity
                }
            }
        }
    }

    func publish(
        _ plan: DeviceModelPlan, replacing old: DeviceModelDisk.Receipt?
    ) throws -> DeviceModelInstallation {
        let directory = disk.directory(plan.offer)
        let folder = disk.repository(plan.offer)
        let receipt = try verify(plan)
        try disk.publish(DeviceModelDisk.State(installed: receipt), in: folder)
        if let old {
            let oldDirectory = disk.directory(old.plan.offer)
            verified[oldDirectory] = nil
            publishedBy[oldDirectory] = nil
        }
        publishedBy[directory] = DeviceModelTransferContext.id
        prepared[directory] = nil
        // An interrupted cleanup is retried during the next inventory reconciliation.
        do {
            try disk.reconcile(DeviceModelDisk.State(installed: receipt), in: folder)
        } catch {
            let release = DeviceModelDownloadLog.release(plan.offer)
            let reason = DeviceModelDownloadLog.reason(error)
            LogManager.warning("Model cleanup deferred release=\(release) reason=\(reason)")
        }
        return installation(plan)
    }

    func download(
        _ file: DeviceModelPlan.File,
        offer: DeviceModelOffer,
        offset: Int64,
        progress: @escaping @Sendable (Int64) -> Void
    ) async throws {
        let directory = disk.directory(offer)
        let url = directory.appending(component: file.name)
        if let data = prepared[directory]?.assets[file.name] {
            try data.write(to: url, options: .atomic)
            return
        }
        let request = try DeviceModelRequest(offer: offer, file: file, offset: offset)
        let handle = try disk.open(url, offset: offset)
        defer { try? handle.close() }
        do {
            _ = try await transport.fetch(request, to: handle, progress: progress)
            try Task.checkCancellation()
            try handle.synchronize()
        } catch {
            try Task.checkCancellation()
            if let failure = error as? DeviceModelStoreError, failure == .invalidRange || failure == .integrity {
                try FileManager.default.removeItem(at: url)
                LogManager.warning("\(request.logContext) discarded partial file reason=\(failure.rawValue)")
            }
            throw error
        }
    }

    func installation(_ plan: DeviceModelPlan) -> DeviceModelInstallation {
        let directory = disk.directory(plan.offer)
        var item = DeviceModelInstallation(plan: plan, directory: directory)
        guard let cached = verified[directory], cached.receipt.plan == plan, plan.hasTrustedSource else { return item }
        item.context = cached.context
        guard cached.supportsArchitecture != false else { return item }
        // Only inspect the template after publication or a successful integrity check, once per verified snapshot.
        if let supported = cached.supportsTools {
            item.supportsTools = supported
        } else {
            item.supportsTools = MLXLocalModel.supportsTools(in: directory)
            verified[directory]?.supportsTools = item.supportsTools
            let release = DeviceModelDownloadLog.release(plan.offer)
            LogManager.debug("MLX template release=\(release) supportsTools=\(item.supportsTools)")
        }
        return item
    }
}

private extension DeviceModelStore {
    func logRecovery(_ partials: [DeviceModelPlan], invalidRecords: Int, integrityFailures: Int) {
        let paused = partials.count { jobs[$0.offer.repoID] == nil }
        let summary = "paused=\(paused) invalidRecords=\(invalidRecords) integrityFailures=\(integrityFailures)"
        guard lastRecoverySummary != summary else { return }
        lastRecoverySummary = summary
        if invalidRecords + integrityFailures > 0 {
            LogManager.warning("Model recovery skipped unreadable entries \(summary)")
        } else if paused > 0 {
            LogManager.info("Model recovery found partial downloads \(summary)")
        }
    }

    func supportsArchitecture(_ item: DeviceModelInstallation) async throws -> Bool {
        guard let cached = verified[item.directory], cached.receipt.plan == item.plan else { return false }
        if let supported = cached.supportsArchitecture { return supported }
        guard let type = cached.context?.modelType else { return false }
        let config = try Data(contentsOf: item.directory.appending(component: "config.json"))
        let supported = await DeviceModelVerifier.supportsArchitecture(config, type: type, plan: item.plan)
        try Task.checkCancellation()
        guard verified[item.directory]?.receipt == cached.receipt else { return false }
        verified[item.directory]?.supportsArchitecture = supported
        return supported
    }

    func isIntact(_ receipt: DeviceModelDisk.Receipt) throws -> Bool {
        let directory = disk.directory(receipt.plan.offer)
        do {
            if let cached = verified[directory], cached.receipt == receipt,
               try disk.snapshot(receipt.plan) == cached.snapshot { return true }
            return try verify(receipt.plan, expected: receipt) == receipt
        } catch is DeviceModelStoreError {
            verified[directory] = nil
            return false
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            verified[directory] = nil
            return false
        }
    }

    func verify(_ plan: DeviceModelPlan, expected: DeviceModelDisk.Receipt? = nil) throws -> DeviceModelDisk.Receipt {
        let directory = disk.directory(plan.offer)
        let mode = expected == nil ? "install" : "recovery"
        let context = "Model verification mode=\(mode) release=\(DeviceModelDownloadLog.release(plan.offer))"
        LogManager.info("\(context) files=\(plan.files.count) bytes=\(plan.totalBytes)")
        let before = try disk.snapshot(plan)
        var hashes: [String: String] = [:]
        var hasQuantizedWeights = false
        var supported = true
        var modelContext: DeviceModelContext?
        var weightMap: [String: String]?
        // Check the index before interpreting any shards, including after an interrupted download.
        let index = plan.files.filter { $0.name == DeviceModelPlan.indexName }
        for file in index + plan.files.filter({ $0.name != DeviceModelPlan.indexName }) {
            do {
                let result = try DeviceModelVerifier.verify(file, in: directory, plan: plan, weightMap: weightMap)
                hashes[file.name] = result.hash
                if let context = result.context { modelContext = context }
                hasQuantizedWeights = hasQuantizedWeights || result.hasQuantizedWeights
                supported = supported && result.supported
                if let expected, hashes[file.name] != expected.hashes[file.name] {
                    throw DeviceModelStoreError.integrity
                }
                if file.name == DeviceModelPlan.indexName {
                    weightMap = try plan.weightMap(Data(contentsOf: directory.appending(component: file.name)))
                }
            } catch let error as DeviceModelStoreError {
                try FileManager.default.removeItem(at: directory.appending(component: file.name))
                let asset = DeviceModelDownloadLog.asset(file)
                LogManager.warning("\(context) removed invalid asset=\(asset) reason=\(error.rawValue)")
                throw error
            }
        }
        guard try disk.snapshot(plan) == before else {
            LogManager.warning("\(context) files changed during verification")
            throw DeviceModelStoreError.integrity
        }
        if expected == nil && !hasQuantizedWeights {
            LogManager.warning("\(context) no quantized weights")
            throw DeviceModelStoreError.integrity
        }
        if expected == nil && !supported { throw DeviceModelStoreError.unsupported }
        let receipt = DeviceModelDisk.Receipt(plan: plan, hashes: hashes)
        // Fresh transfers already checked the registry. A recovered receipt needs that check once per process.
        let previous = verified[directory]
        let eligible = previous?.receipt == receipt ? previous?.supportsArchitecture : nil
        let compatible = supported && hasQuantizedWeights
        verified[directory] = Verified(
            receipt: receipt, snapshot: before, context: modelContext,
            supportsArchitecture: compatible ? (expected == nil ? true : eligible) : false
        )
        LogManager.success("\(context) integrity verified supportedFormat=\(compatible)")
        return receipt
    }
}
