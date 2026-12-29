//
//  LogUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

@MainActor
protocol LogUseCaseProtocol {
    func execute(_ entry: LogEntry)
}

struct LogUseCase: LogUseCaseProtocol {
    func execute(_ entry: LogEntry) {
        LogManager.log(entry)
    }
}
