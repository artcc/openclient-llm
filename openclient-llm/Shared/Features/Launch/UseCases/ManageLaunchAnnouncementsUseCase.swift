//
//  ManageLaunchAnnouncementsUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

@MainActor
protocol ManageLaunchAnnouncementsUseCaseProtocol {
    var hasExternalEntry: Bool { get }
    var hasSelectedNews: Bool { get }
    func recordExternalEntry()
    func releaseUnpresentedNews()
    func selectBanner()
    func recordFreshInstall(version: String?)
    func selectNewsIfEligible(_ news: RemoteWhatsNew) -> Bool
    func acknowledgeNews(id: String)
    func isBannerDismissed(key: String) -> Bool
    func dismissBanner(key: String)
}

@MainActor
struct ManageLaunchAnnouncementsUseCase: ManageLaunchAnnouncementsUseCaseProtocol {
    private let settings: SettingsManagerProtocol
    private let session: LaunchAnnouncementSessionProtocol

    init(
        settings: SettingsManagerProtocol = SettingsManager(),
        session: LaunchAnnouncementSessionProtocol = LaunchAnnouncementSession.shared
    ) {
        self.settings = settings
        self.session = session
    }

    var hasExternalEntry: Bool { session.hasExternalEntry }
    var hasSelectedNews: Bool { session.presentation == .whatsNew }

    func recordExternalEntry() { session.hasExternalEntry = true }

    func releaseUnpresentedNews() { session.presentation = .undecided }

    func selectBanner() { session.presentation = .banner }

    func recordFreshInstall(version: String?) { settings.freshInstallVersion = version }

    func selectNewsIfEligible(_ news: RemoteWhatsNew) -> Bool {
        guard session.canPresentNews, settings.freshInstallVersion != news.version,
              !settings.seenWhatsNewIDs.contains(news.id) else { return false }
        session.presentation = .whatsNew
        return true
    }

    func acknowledgeNews(id: String) { settings.seenWhatsNewIDs.insert(id) }

    func isBannerDismissed(key: String) -> Bool { settings.getDismissedRemoteBannerKey() == key }

    func dismissBanner(key: String) { settings.setDismissedRemoteBannerKey(key) }
}
