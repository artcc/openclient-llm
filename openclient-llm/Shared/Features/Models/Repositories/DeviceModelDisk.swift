//
//  DeviceModelDisk.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import CryptoKit
import Foundation

nonisolated struct DeviceModelDisk: Sendable {
    struct Receipt: Codable, Equatable, Sendable {
        let plan: DeviceModelPlan
        let hashes: [String: String]
    }

    struct State: Codable, Sendable {
        var installed: Receipt?
        var partial: DeviceModelPlan?
    }

    private struct InstalledRecord: Decodable, Sendable {
        let installed: Receipt
    }

    struct Stamp: Equatable, Sendable {
        let size: Int64
        let modified: Date
        let inode: UInt64
    }

    let root: URL
    private var manager: FileManager { .default }
    private let stateName = "state.json"

    static func availableBytes(at url: URL) throws -> Int64 {
        let values = try url.resourceValues(forKeys: [
            .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey,
        ])
        return values.volumeAvailableCapacityForImportantUsage ?? Int64(values.volumeAvailableCapacity ?? 0)
    }

    func repository(_ offer: DeviceModelOffer) -> URL {
        let key = SHA256.hash(data: Data(offer.repoID.utf8)).map { String(format: "%02x", $0) }.joined()
        return root.appending(component: key, directoryHint: .isDirectory)
    }

    func directory(_ offer: DeviceModelOffer) -> URL {
        repository(offer).appending(component: offer.commit, directoryHint: .isDirectory)
    }

    func createRepository(_ offer: DeviceModelOffer) throws {
        var url = root
        try ensureDirectory(url)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
        try ensureDirectory(repository(offer))
    }

    func repositories() throws -> [URL] {
        guard manager.fileExists(atPath: root.path) else { return [] }
        try checkDirectory(root)
        return try contents(root).filter { $0.lastPathComponent.wholeMatch(of: /[0-9a-f]{64}/) != nil }
    }

    func state(in folder: URL) throws -> State {
        guard let data = try stateData(in: folder) else { return State() }
        return try decodeState(data, in: folder)
    }

    func stateForDiscard(_ offer: DeviceModelOffer, protectingInstallation: Bool) throws -> State? {
        let folder = repository(offer)
        do {
            guard let data = try stateData(in: folder) else { return nil }
            return try decodeState(data, in: folder)
        } catch DeviceModelStoreError.invalidMetadata {
            guard offer.hasValidFormat, !protectingInstallation else { throw DeviceModelStoreError.invalidMetadata }
        }

        try publish(State(), in: folder)
        try reconcile(State(), in: folder)
        LogManager.warning("Discarded invalid model record release=\(DeviceModelDownloadLog.release(offer))")
        return nil
    }

    private func stateData(in folder: URL) throws -> Data? {
        try checkDirectory(root)
        try checkDirectory(folder)
        let url = folder.appending(component: stateName)
        guard manager.fileExists(atPath: url.path) else { return nil }
        guard try stamp(url).size <= 128_000 else { throw DeviceModelStoreError.invalidMetadata }
        return try Data(contentsOf: url)
    }

    private func decodeState(_ data: Data, in folder: URL) throws -> State {
        func validate(_ plan: DeviceModelPlan) throws {
            try plan.validate(recovering: true)
            guard repository(plan.offer).lastPathComponent == folder.lastPathComponent else {
                throw DeviceModelStoreError.invalidMetadata
            }
        }
        let decoder = JSONDecoder()
        if let state = try? decoder.decode(State.self, from: data) {
            if let installed = state.installed { try validate(installed.plan) }
            guard let partial = state.partial else { return state }
            if partial.offer.commit != state.installed?.plan.offer.commit, (try? validate(partial)) != nil {
                return state
            }
        }
        // A damaged partial must not hide a valid receipt, even when the offer was withdrawn.
        guard let record = try? decoder.decode(InstalledRecord.self, from: data) else {
            throw DeviceModelStoreError.invalidMetadata
        }
        try validate(record.installed.plan)
        LogManager.warning("Ignoring invalid partial download alongside an installed model")
        return State(installed: record.installed)
    }

    // Both revisions live on the same volume. The single atomic pointer is the publication boundary;
    // a crash before or after it leaves an unambiguous owner for every live directory.
    func publish(_ state: State, in folder: URL) throws {
        let data = try JSONEncoder().encode(state)
        try Task.checkCancellation()
        try data.write(to: folder.appending(component: stateName), options: .atomic)
    }

    func reconcile(_ state: State, in folder: URL) throws {
        let revisions = [state.installed?.plan.offer.commit, state.partial?.offer.commit].compactMap { $0 }
        if revisions.isEmpty {
            try manager.removeItem(at: folder)
            return
        }
        for item in try contents(folder) where item.lastPathComponent != stateName {
            if !revisions.contains(item.lastPathComponent) { try manager.removeItem(at: item) }
        }
    }

    func partialSizes(_ plan: DeviceModelPlan) throws -> [String: Int64] {
        let folder = directory(plan.offer)
        try ensureDirectory(folder)
        var sizes: [String: Int64] = [:]
        var discarded = 0
        for url in try contents(folder) {
            let name = url.lastPathComponent
            do {
                let info = try stamp(url)
                guard let file = plan.files.first(where: { $0.name == name }), info.size <= file.size else {
                    throw DeviceModelStoreError.integrity
                }
                sizes[name] = info.size
            } catch DeviceModelStoreError.integrity {
                try manager.removeItem(at: url)
                discarded += 1
            }
        }
        if discarded > 0 {
            let release = DeviceModelDownloadLog.release(plan.offer)
            LogManager.warning("Removed invalid partial model files release=\(release) count=\(discarded)")
        }
        return sizes
    }

    func snapshot(_ plan: DeviceModelPlan) throws -> [String: Stamp] {
        let folder = directory(plan.offer)
        try checkDirectory(folder)
        let items = try contents(folder)
        guard items.count == plan.files.count else { throw DeviceModelStoreError.integrity }
        var result: [String: Stamp] = [:]
        for url in items {
            let info = try stamp(url)
            let name = url.lastPathComponent
            guard info.size == plan.files.first(where: { $0.name == name })?.size else {
                throw DeviceModelStoreError.integrity
            }
            result[name] = info
        }
        return result
    }

    func open(_ url: URL, offset: Int64) throws -> FileHandle {
        if offset == 0 {
            try Data().write(to: url, options: .atomic)
        }
        guard try stamp(url).size == offset else { throw DeviceModelStoreError.integrity }
        let handle = try FileHandle(forWritingTo: url)
        try handle.seek(toOffset: UInt64(offset))
        return handle
    }

    func inventory(installed: [DeviceModelInstallation], partials: [DeviceModelPlan]) throws -> DeviceModelInventory {
        var partialBytes: [String: Int64] = [:]
        var directories: [String: String] = [:]
        for plan in partials {
            directories[directory(plan.offer).standardizedFileURL.path] = plan.offer.repoID
        }
        let total = try totalBytes { file, bytes in
            guard !directories.isEmpty,
                  let repoID = directories[file.deletingLastPathComponent().standardizedFileURL.path] else { return }
            partialBytes[repoID, default: 0] += bytes
        }
        return DeviceModelInventory(
            installed: installed.sorted { $0.plan.offer.repoID < $1.plan.offer.repoID },
            partials: partials.sorted { $0.offer.repoID < $1.offer.repoID },
            totalBytes: total, partialBytes: partialBytes
        )
    }

    func totalBytes(countFile: (URL, Int64) -> Void = { _, _ in }) throws -> Int64 {
        guard manager.fileExists(atPath: root.path) else { return 0 }
        try checkDirectory(root)
        guard let items = manager.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey])
        else { throw DeviceModelStoreError.storage }
        var total: Int64 = 0
        for case let url as URL in items {
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            if values.isRegularFile == true {
                let bytes = Int64(values.fileSize ?? 0)
                guard bytes >= 0, bytes <= Int64.max - total else { throw DeviceModelStoreError.storage }
                total += bytes
                countFile(url, bytes)
            }
        }
        return total
    }

    func reset() throws {
        if manager.fileExists(atPath: root.path) { try manager.removeItem(at: root) }
    }

    private func contents(_ folder: URL) throws -> [URL] {
        try manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
    }

    private func ensureDirectory(_ folder: URL) throws {
        if !manager.fileExists(atPath: folder.path) {
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try checkDirectory(folder)
    }

    private func checkDirectory(_ folder: URL) throws {
        let attributes = try manager.attributesOfItem(atPath: folder.path)
        guard attributes[.type] as? FileAttributeType == .typeDirectory else { throw DeviceModelStoreError.integrity }
    }

    private func stamp(_ url: URL) throws -> Stamp {
        let attributes = try manager.attributesOfItem(atPath: url.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              (attributes[.referenceCount] as? NSNumber)?.intValue == 1,
              let size = attributes[.size] as? NSNumber,
              let date = attributes[.modificationDate] as? Date,
              let inode = attributes[.systemFileNumber] as? NSNumber else { throw DeviceModelStoreError.integrity }
        return Stamp(size: size.int64Value, modified: date, inode: inode.uint64Value)
    }
}
