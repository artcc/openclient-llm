//
//  LogEntry.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

nonisolated struct LogEntry: Sendable {
    enum Level: String, Sendable {
        case debug = "🔍 DEBUG"
        case info = "ℹ️ INFO"
        case warning = "⚠️ WARNING"
        case error = "❌ ERROR"
        case network = "🌐 NETWORK"
        case success = "✅ SUCCESS"
    }

    let level: Level
    let message: String
    let file: String
    let function: String
    let line: Int

    init(_ level: Level, _ message: String, file: String = #file, function: String = #function, line: Int = #line) {
        self.level = level
        self.message = message
        self.file = file
        self.function = function
        self.line = line
    }
}
