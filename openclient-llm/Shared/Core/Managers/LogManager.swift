//
//  LogManager.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 31/03/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

nonisolated enum LogManager {
    // MARK: - Public

    static func debug(
        _ message: String,
        file: String = #file,
        function: String = #function,
        line: Int = #line
    ) {
        log(.init(.debug, message, file: file, function: function, line: line))
    }

    static func info(
        _ message: String,
        file: String = #file,
        function: String = #function,
        line: Int = #line
    ) {
        log(.init(.info, message, file: file, function: function, line: line))
    }

    static func warning(
        _ message: String,
        file: String = #file,
        function: String = #function,
        line: Int = #line
    ) {
        log(.init(.warning, message, file: file, function: function, line: line))
    }

    static func error(
        _ message: String,
        file: String = #file,
        function: String = #function,
        line: Int = #line
    ) {
        log(.init(.error, message, file: file, function: function, line: line))
    }

    static func network(
        _ message: String,
        file: String = #file,
        function: String = #function,
        line: Int = #line
    ) {
        log(.init(.network, message, file: file, function: function, line: line))
    }

    static func success(
        _ message: String,
        file: String = #file,
        function: String = #function,
        line: Int = #line
    ) {
        log(.init(.success, message, file: file, function: function, line: line))
    }

    static func log(_ entry: LogEntry) {
        #if DEBUG
        let fileName = URL(fileURLWithPath: entry.file).deletingPathExtension().lastPathComponent
        let source = "[\(fileName):\(entry.line)] \(entry.function)"
        print("[\(makeTimestamp())] \(entry.level.rawValue) \(source) → \(entry.message)")
        #endif
    }

    private static func makeTimestamp() -> String {
        let components = Calendar.current.dateComponents([.hour, .minute, .second, .nanosecond], from: Date())
        return String(
            format: "%02d:%02d:%02d.%03d",
            components.hour ?? 0,
            components.minute ?? 0,
            components.second ?? 0,
            (components.nanosecond ?? 0) / 1_000_000
        )
    }
}
