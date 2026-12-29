//
//  ManageLaunchAnnouncementsUseCase.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

@MainActor
protocol ManageLaunchAnnouncementsUseCaseProtocol {
    func recordFreshInstall(version: String?)
    func shouldShow(_ news: RemoteWhatsNew) -> Bool
    func acknowledgeNews(id: String)
    func isBannerDismissed(key: String) -> Bool
    func dismissBanner(key: String)
}

@MainActor
struct ManageLaunchAnnouncementsUseCase: ManageLaunchAnnouncementsUseCaseProtocol {
    private let settings: SettingsManagerProtocol

    init(settings: SettingsManagerProtocol = SettingsManager()) {
        self.settings = settings
    }

    func recordFreshInstall(version: String?) { settings.freshInstallVersion = version }

    func shouldShow(_ news: RemoteWhatsNew) -> Bool {
        settings.freshInstallVersion != news.version && !settings.seenWhatsNewIDs.contains(news.id)
    }

    func acknowledgeNews(id: String) { settings.seenWhatsNewIDs.insert(id) }

    func isBannerDismissed(key: String) -> Bool { settings.getDismissedRemoteBannerKey() == key }

    func dismissBanner(key: String) { settings.setDismissedRemoteBannerKey(key) }
}
