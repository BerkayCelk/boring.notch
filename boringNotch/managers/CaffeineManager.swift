//
//  CaffeineManager.swift
//  boringNotch
//
//  Caffeine mode: keeps the display and idle system awake while enabled.
//

import Combine
import Defaults
import Foundation
import SwiftUI

final class CaffeineManager: ObservableObject {
    static let shared = CaffeineManager()

    @Published private(set) var isActive: Bool = false

    private var activity: NSObjectProtocol?

    private init() {
        // Resume a persisted caffeine session after relaunch.
        if Defaults[.caffeineEnabled] {
            start()
        }
    }

    /// Toggles caffeine mode and persists the new state.
    func toggle() {
        if isActive {
            stop()
        } else {
            start()
        }
    }

    /// Sets caffeine mode to an explicit state.
    func set(_ enabled: Bool) {
        if enabled != isActive {
            toggle()
        }
    }

    private func start() {
        guard !isActive else { return }
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled],
            reason: "Caffeine mode keeps the display and system awake"
        )
        isActive = true
        Defaults[.caffeineEnabled] = true
    }

    private func stop() {
        guard isActive else { return }
        if let activity {
            ProcessInfo.processInfo.endActivity(activity)
        }
        activity = nil
        isActive = false
        Defaults[.caffeineEnabled] = false
    }
}

/// Menu bar item mirroring the in-notch caffeine toggle.
struct CaffeineMenuToggle: View {
    @ObservedObject private var caffeine = CaffeineManager.shared

    var body: some View {
        Button {
            caffeine.toggle()
        } label: {
            Text(caffeine.isActive ? "Caffeine: On" : "Caffeine: Off")
        }
    }
}
