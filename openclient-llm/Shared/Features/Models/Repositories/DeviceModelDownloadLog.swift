//
//  DeviceModelDownloadLog.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import CryptoKit
import Foundation

nonisolated enum DeviceModelDownloadLog {
    // Neither the catalog nor a recovered manifest is a trusted source of diagnostic text.
    static func release(_ offer: DeviceModelOffer) -> String {
        let key = Data("\(offer.repoID)@\(offer.commit)".utf8)
        return SHA256.hash(data: key).prefix(6).map { String(format: "%02x", $0) }.joined()
    }

    static func asset(_ file: DeviceModelPlan.File) -> String {
        switch file.name {
        case "config.json": "configuration"
        case "tokenizer_config.json": "tokenizerConfig"
        case "tokenizer.json": "tokenizer"
        case "chat_template.jinja": "template"
        case DeviceModelPlan.indexName: "index"
        default: file.isWeight ? "weights" : "auxiliary"
        }
    }

    static func reason(_ error: any Error) -> String {
        if let failure = error as? DeviceModelStoreError { return failure.rawValue }
        if error is CancellationError { return "cancelled" }
        let failure = error as NSError
        switch failure.domain {
        case NSURLErrorDomain: return "url:\(failure.code)"
        case NSCocoaErrorDomain: return "cocoa:\(failure.code)"
        case NSPOSIXErrorDomain: return "posix:\(failure.code)"
        default: return "unknown"
        }
    }
}
