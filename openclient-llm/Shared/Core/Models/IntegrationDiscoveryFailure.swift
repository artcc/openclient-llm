//
//  IntegrationDiscoveryFailure.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 02/01/2027.
//  Copyright © 2027 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

// Only catalog requests can establish that an optional route is unavailable.
nonisolated enum IntegrationDiscoveryFailure: Sendable, Equatable {
    case unavailable
    case authentication
    case accessDenied
    case connection
    case rateLimited
    case other

    init(_ error: Error) {
        switch error {
        case SkillHubError.unavailable, APIError.httpError(404), APIError.httpError(405),
             APIError.httpError(410), APIError.httpError(501):
            self = .unavailable
        case APIError.unauthorized, APIError.httpError(401):
            self = .authentication
        case SkillHubError.accessDenied, APIError.httpError(403):
            self = .accessDenied
        case APIError.networkError, APIError.serverUnreachable, is URLError:
            self = .connection
        case APIError.rateLimited, APIError.httpError(429):
            self = .rateLimited
        default:
            self = .other
        }
    }
}
