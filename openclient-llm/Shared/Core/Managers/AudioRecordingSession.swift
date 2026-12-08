//
//  AudioRecordingSession.swift
//  openclient-llm
//
//  Created by Arturo Carretero Calvo on 21/10/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import AVFoundation
import Foundation

@MainActor
protocol AudioRecordingSessionProtocol: AnyObject {
    var isRecording: Bool { get }
    var currentTime: TimeInterval { get }

    func requestPermission() async -> Bool
    func record(to url: URL) throws -> Bool
    func stop()
}

@MainActor
final class AudioRecordingSession: AudioRecordingSessionProtocol {
    private var recorder: AVAudioRecorder?
    #if os(iOS)
    // Each recorder holds one token from successful session activation until it stops.
    @MainActor
    final class CaptureOwnership {
        init() { AudioRecordingSession.ownerCount += 1 }
        isolated deinit { AudioRecordingSession.ownerCount -= 1 }
    }

    private static var ownerCount = 0
    static var hasCaptureOwner: Bool { ownerCount > 0 }

    private var captureOwnership: CaptureOwnership?
    #endif

    var isRecording: Bool { recorder?.isRecording ?? false }
    var currentTime: TimeInterval { recorder?.currentTime ?? 0 }

    func requestPermission() async -> Bool {
        #if os(iOS)
        return await AVAudioApplication.requestRecordPermission()
        #else
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .audio)
        default: return false
        }
        #endif
    }

    func record(to url: URL) throws -> Bool {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
        try session.setActive(true)
        if captureOwnership == nil { captureOwnership = CaptureOwnership() }
        #endif

        recorder = try AVAudioRecorder(url: url, settings: [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44100,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ])
        return recorder?.record() == true
    }

    func stop() {
        recorder?.stop()
        recorder = nil
        #if os(iOS)
        guard captureOwnership != nil else { return }
        captureOwnership = nil
        guard !Self.hasCaptureOwner else { return }
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        } catch {
            LogManager.error("Failed to deactivate the recording audio session")
        }
        #endif
    }
}
