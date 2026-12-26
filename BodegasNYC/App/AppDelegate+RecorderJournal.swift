import SwiftData
import UIKit

extension RecorderJournal {
    /// This process's journal, beside `container`'s store, under the next run
    /// number; `nil` for a store in memory. Touches `userDefaults` and no
    /// file (#317 eng E7).
    static func live(besideStoreOf container: ModelContainer, userDefaults: UserDefaults) -> RecorderJournal? {
        guard let storeFolder = container.storeFolder else { return nil }
        let run = userDefaults.integer(forKey: runDefaultsKey) + 1
        userDefaults.set(run, forKey: runDefaultsKey)
        return RecorderJournal(
            folder: storeFolder.appending(path: folderName, directoryHint: .isDirectory),
            run: run
        )
    }
}

// What the app itself tells the recorder's journal (#317).
extension AppDelegate {
    /// The process's launch, before the recorder resumes, then the app's
    /// comings and goings; the recorder writes them only while recording is
    /// turned on. Nothing without a journal.
    func startJournal(of recorder: WalkRecorder, appNotifications: NotificationCenter, isBackgroundLaunch: Bool) {
        guard recorder.journal != nil else { return }
        let system = ProcessInfo.processInfo.operatingSystemVersion
        recorder.appDidLaunch(RecorderJournal.Launch(
            isBackground: isBackgroundLaunch,
            build: Int(Bundle.main.appVersion.build) ?? 0,
            osMajor: system.majorVersion,
            osMinor: system.minorVersion
        ))
        let observed: [(Selector, Notification.Name)] = [
            (#selector(appDidBecomeActive), UIApplication.didBecomeActiveNotification),
            (#selector(appDidEnterBackground), UIApplication.didEnterBackgroundNotification),
            (#selector(appDidReceiveMemoryWarning), UIApplication.didReceiveMemoryWarningNotification)
        ]
        for (selector, name) in observed {
            appNotifications.addObserver(self, selector: selector, name: name, object: nil)
        }
    }

    @objc private func appDidBecomeActive() { walkRecorder?.appDid(.scene(.active)) }
    @objc private func appDidEnterBackground() { walkRecorder?.appDid(.scene(.background)) }
    @objc private func appDidReceiveMemoryWarning() { walkRecorder?.appDid(.memoryWarning) }

    func applicationWillTerminate(_ application: UIApplication) { walkRecorder?.appDid(.terminate) }
}
