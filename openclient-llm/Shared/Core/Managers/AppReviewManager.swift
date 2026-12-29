//
//  AppReviewManager.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 09/08/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import Foundation

@MainActor
protocol AppReviewManagerProtocol {
    var responseCount: Int { get }
    var activeDays: Int { get }
    var lastRequest: Date? { get }
    var lastVersion: String? { get }
    var hasRequestedReview: Bool { get }
    var hasPresentedNews: Bool { get }
    func recordResponse(at date: Date)
    func recordRequest(at date: Date, version: String)
}

@MainActor
final class AppReviewManager: AppReviewManagerProtocol {
    private enum Key: String, CaseIterable {
        case responses = "appReview.responses"
        case activeDays = "appReview.activeDays"
        case lastActiveDay = "appReview.lastActiveDay"
        case lastRequest = "appReview.lastRequest"
        case lastVersion = "appReview.lastVersion"
    }

    private let defaults: UserDefaults
    private let session: LaunchAnnouncementSession
    private let timeZone: TimeZone

    var responseCount: Int { defaults.integer(forKey: Key.responses.rawValue) }
    var activeDays: Int { defaults.integer(forKey: Key.activeDays.rawValue) }
    var lastRequest: Date? { defaults.object(forKey: Key.lastRequest.rawValue) as? Date }
    var lastVersion: String? { defaults.string(forKey: Key.lastVersion.rawValue) }
    var hasRequestedReview: Bool { session.hasRequestedReview }
    var hasPresentedNews: Bool { session.presentation == .whatsNew }

    init(
        defaults: UserDefaults = .standard,
        session: LaunchAnnouncementSession = .shared,
        timeZone: TimeZone = .autoupdatingCurrent
    ) {
        self.defaults = defaults
        self.session = session
        self.timeZone = timeZone
    }

    static func reset(in defaults: UserDefaults) {
        for key in Key.allCases {
            defaults.removeObject(forKey: key.rawValue)
        }
    }

    func recordResponse(at date: Date) {
        let today = date.formatted(Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day())
        if today > (defaults.string(forKey: Key.lastActiveDay.rawValue) ?? "") {
            defaults.set(activeDays + 1, forKey: Key.activeDays.rawValue)
            defaults.set(today, forKey: Key.lastActiveDay.rawValue)
        }
        defaults.set(responseCount + 1, forKey: Key.responses.rawValue)
    }

    func recordRequest(at date: Date, version: String) {
        session.hasRequestedReview = true
        defaults.set(date, forKey: Key.lastRequest.rawValue)
        defaults.set(version, forKey: Key.lastVersion.rawValue)
    }
}
