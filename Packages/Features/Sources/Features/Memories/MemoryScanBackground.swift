import Foundation
#if os(iOS)
    import BackgroundTasks
#endif

#if os(iOS)
    /// Carries the whole-library scan on while the app isn't open (#290): a background processing
    /// task that iOS runs when the phone is idle and charging. Register once at launch, schedule
    /// whenever the app goes to the background and there's still photos to look at.
    public enum MemoryScanBackground {
        /// Must match `BGTaskSchedulerPermittedIdentifiers` in the app's Info.plist.
        public static let identifier = "app.artifacts.Artifacts.memories-scan"

        /// Call once, before the app finishes launching.
        public static func register() {
            BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
                guard let task = task as? BGProcessingTask else { return }
                handle(TaskBox(task))
            }
        }

        /// Asks iOS to wake the app for the scan, if there's more of the library to look at.
        @MainActor
        public static func scheduleIfNeeded() {
            guard MemoryScanner.shared.hasWork else { return }
            let request = BGProcessingTaskRequest(identifier: identifier)
            // Reading photos is slow and uses MapKit: only while charging, and with a connection.
            request.requiresExternalPower = true
            request.requiresNetworkConnectivity = true
            request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
            try? BGTaskScheduler.shared.submit(request)
        }

        private static func handle(_ box: TaskBox) {
            let work = Task { @MainActor in
                let scanner = MemoryScanner.shared
                guard scanner.hasWork else {
                    box.task.setTaskCompleted(success: true)
                    return
                }
                await scanner.run()
                let done = scanner.phase == .finished
                if !done {
                    scheduleIfNeeded()
                }
                box.task.setTaskCompleted(success: done)
            }
            // iOS wants the phone back: save where we got to, and go again another night.
            box.task.expirationHandler = {
                Task { @MainActor in
                    MemoryScanner.shared.pause()
                }
                work.cancel()
            }
        }

        /// `BGProcessingTask` isn't `Sendable`, but iOS hands it to us once and we only call it from
        /// the one task and its expiration handler.
        private final class TaskBox: @unchecked Sendable {
            let task: BGProcessingTask

            init(_ task: BGProcessingTask) {
                self.task = task
            }
        }
    }
#else
    /// macOS (package tests only) has no background tasks: nothing to register or schedule.
    public enum MemoryScanBackground {
        public static let identifier = "app.artifacts.Artifacts.memories-scan"

        public static func register() {}

        @MainActor
        public static func scheduleIfNeeded() {}
    }
#endif
