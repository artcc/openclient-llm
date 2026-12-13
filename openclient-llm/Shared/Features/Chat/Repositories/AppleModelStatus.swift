//
//  AppleModelStatus.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation
import FoundationModels

@MainActor
enum AppleModelStatus {
    static var unavailableReason: String? {
        AppleChatError.unavailability(of: .default)?.errorDescription
    }

    static var contextSize: Int {
        SystemLanguageModel.default.contextSize
    }
}

nonisolated enum AppleChatError: LocalizedError, Equatable {
    case ineligible
    case disabled
    case notReady
    case unavailable
    case unsupportedLanguage
    case contextExceeded
    case guardrail
    case refusal
    case unsupportedTools
    case unsupportedImage
    case unreadableDocument
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .ineligible:
            String(localized: "This device does not support Apple Intelligence.")
        case .disabled:
            String(localized: "Turn on Apple Intelligence in Apple Intelligence & Siri settings.")
        case .notReady:
            String(localized: "The Apple Intelligence model is not ready yet. Try again later.")
        case .unavailable:
            String(localized: "Apple Intelligence is temporarily unavailable. Try again later.")
        case .unsupportedLanguage:
            String(localized: "Apple Intelligence does not support this language or locale.")
        case .contextExceeded:
            String(localized: "Apple Intelligence reached its context limit. Shorten the message or start a new chat.")
        case .guardrail:
            String(localized: "Apple Intelligence blocked this request or response for safety reasons.")
        case .refusal:
            String(localized: "Apple Intelligence declined to answer this request.")
        case .unsupportedTools:
            String(localized: "Apple Intelligence cannot use one of the selected tool definitions.")
        case .unsupportedImage:
            String(localized: "This Apple Intelligence chat only supports text. Remove the image to continue.")
        case .unreadableDocument:
            String(localized: "Could not read the text of the attached document.")
        case .invalidResponse:
            String(localized: "Apple Intelligence could not complete the response. Please try again.")
        }
    }

    static func unavailability(of model: SystemLanguageModel) -> Self? {
        unavailability(model.availability, supportsLocale: model.supportsLocale())
    }

    static func unavailability(
        _ availability: SystemLanguageModel.Availability,
        supportsLocale: @autoclosure () -> Bool
    ) -> Self? {
        switch availability {
        case .available: supportsLocale() ? nil : .unsupportedLanguage
        case .unavailable(.deviceNotEligible): .ineligible
        case .unavailable(.appleIntelligenceNotEnabled): .disabled
        case .unavailable(.modelNotReady): .notReady
        case .unavailable: .unavailable
        }
    }

    static func sanitized(_ error: Error) -> Self {
        if let error = error as? Self { return error }
        if error is GenerationSchema.SchemaError { return .unsupportedTools }
        #if compiler(>=6.4)
        if #available(iOS 27, macOS 27, *) {
            if let error = error as? LanguageModelError { return sanitizedModelError(error) }
            if error is SystemLanguageModel.Error { return .notReady }
            if error is LanguageModelSession.Error { return .unavailable }
        }
        #endif
        guard let error = error as? LanguageModelSession.GenerationError else { return .invalidResponse }
        return sanitizedGenerationError(error)
    }

    #if compiler(>=6.4)
    @available(iOS 27, macOS 27, *)
    private static func sanitizedModelError(_ error: LanguageModelError) -> Self {
        switch error {
        case .contextSizeExceeded: return .contextExceeded
        case .unsupportedLanguageOrLocale: return .unsupportedLanguage
        case .guardrailViolation: return .guardrail
        case .refusal: return .refusal
        case .rateLimited, .timeout: return .unavailable
        default: return .invalidResponse
        }
    }
    #endif

    private static func sanitizedGenerationError(_ error: LanguageModelSession.GenerationError) -> Self {
        switch error {
        case .assetsUnavailable: return .notReady
        case .exceededContextWindowSize: return .contextExceeded
        case .unsupportedLanguageOrLocale: return .unsupportedLanguage
        case .guardrailViolation: return .guardrail
        case .refusal: return .refusal
        case .rateLimited, .concurrentRequests: return .unavailable
        default: return .invalidResponse
        }
    }
}
