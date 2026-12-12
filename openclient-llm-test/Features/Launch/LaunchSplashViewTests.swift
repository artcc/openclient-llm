//
//  LaunchSplashViewTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 12/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import AVFoundation
import UIKit
import XCTest
@testable import openclient_llm

@MainActor
final class LaunchSplashViewTests: XCTestCase {
    func test_launchLogo_bundledMovie_isSilentTransparentAndFitsLaunchTransition() async throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "LaunchLogo", withExtension: "mov"))
        let asset = AVURLAsset(url: url)

        let videos = try await asset.loadTracks(withMediaType: .video)
        let audio = try await asset.loadTracks(withMediaType: .audio)
        let video = try XCTUnwrap(videos.first)
        let characteristics = try await video.load(.mediaCharacteristics)
        let frameRate = try await video.load(.nominalFrameRate)
        let duration = try await asset.load(.duration)

        XCTAssertTrue(characteristics.contains(.containsAlphaChannel))
        XCTAssertTrue(audio.isEmpty)
        XCTAssertEqual(frameRate, 60, accuracy: 0.01)
        XCTAssertEqual(duration.seconds, 1.2, accuracy: 0.01)
    }

    func test_launchLogo_staticFrames_loadFromAppBundle() throws {
        let standby = try XCTUnwrap(UIImage(named: "LaunchStandby"))
        let wink = try XCTUnwrap(UIImage(named: "LaunchWink"))
        XCTAssertEqual(standby.size, wink.size)
    }
}
