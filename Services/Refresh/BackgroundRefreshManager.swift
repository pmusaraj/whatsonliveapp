import BackgroundTasks
import Foundation
import os
import SwiftData

private final class UncheckedBGTaskBox: @unchecked Sendable {
    let task: BGAppRefreshTask
    init(_ task: BGAppRefreshTask) {
        self.task = task
    }
}

@MainActor
final class BackgroundRefreshManager {
    static let shared = BackgroundRefreshManager()
    static let homeRefreshTaskIdentifier = "com.musaraj.WhatsOnLive.home-refresh"
    static let dailyRefreshInterval: TimeInterval = 24 * 3600

    private var hasRegistered = false

    private init() {}

    static func makeDailyRefreshRequest(now: Date = .now) -> BGAppRefreshTaskRequest {
        let request = BGAppRefreshTaskRequest(identifier: homeRefreshTaskIdentifier)
        request.earliestBeginDate = now.addingTimeInterval(dailyRefreshInterval)
        return request
    }

    func register() {
        guard !hasRegistered else { return }
        hasRegistered = true

        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: Self.homeRefreshTaskIdentifier,
            using: nil
        ) { task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            let box = UncheckedBGTaskBox(refreshTask)
            Task { @MainActor in
                BackgroundRefreshManager.shared.handleAppRefresh(box.task, dependencies: .shared)
            }
        }
    }

    func scheduleDailyHomeRefresh(now: Date = .now) {
        let request = Self.makeDailyRefreshRequest(now: now)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            // Submission is unavailable in simulators and certain restricted states.
        }
    }

    @discardableResult
    func performHomeRefresh(dependencies: AppDependencies = .shared) async -> Bool {
        let context = dependencies.modelContainer.mainContext
        let bundle = dependencies.serverStore.matchingInputsBundle(modelContext: context)
        let epgByKey = dependencies.serverStore.epgProgramsByKey(modelContext: context)

        async let sportsRefresh: Void = dependencies.sportsGridStore.refreshFeed(
            forceRefresh: true,
            channels: bundle.tvChannels,
            serversByID: bundle.serversByID,
            preferredRegions: dependencies.appStore.preferredRegions,
            epgProgramsByKey: epgByKey,
            prioritizeLiveEvents: true,
            homeFilter: dependencies.appStore.selectedHomeFilter
        )
        async let radioRefresh: Void = dependencies.radioGridStore.refreshFeed(
            forceRefresh: true,
            channels: bundle.radioChannels,
            serversByID: bundle.serversByID,
            preferredLanguages: dependencies.appStore.preferredRadioLanguages
        )
        _ = await (sportsRefresh, radioRefresh)

        return dependencies.sportsGridStore.errorMessage == nil || !dependencies.radioGridStore.stations.isEmpty
    }

    private func handleAppRefresh(_ task: BGAppRefreshTask, dependencies: AppDependencies) {
        scheduleDailyHomeRefresh()

        let box = UncheckedBGTaskBox(task)
        let completionLock = OSAllocatedUnfairLock(initialState: false)
        @Sendable func complete(_ success: Bool) {
            let shouldComplete = completionLock.withLock { completed -> Bool in
                guard !completed else { return false }
                completed = true
                return true
            }
            if shouldComplete {
                box.task.setTaskCompleted(success: success)
            }
        }

        let work = Task { @MainActor in
            let success = await performHomeRefresh(dependencies: dependencies)
            complete(success)
        }

        task.expirationHandler = {
            work.cancel()
            complete(false)
        }
    }
}
