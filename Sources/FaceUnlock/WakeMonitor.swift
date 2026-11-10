import AppKit

@MainActor
class WakeMonitor {

    var observers: [NSObjectProtocol] = []
    var onLockedWake: (() -> Void)?
    var onUnlock: (() -> Void)?

    func start() {
        let wakeNotificationNames: [Notification.Name] = [
            NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidWakeNotification,
        ]

        let notificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter

        for notificationName: Notification.Name in wakeNotificationNames {
            let observer: NSObjectProtocol = notificationCenter.addObserver(
                forName: notificationName,
                object: nil,
                queue: .main,
                using: { [weak self] notification in
                    print(notification.name.rawValue)
                    if ScreenState.isLocked {
                        MainActor.assumeIsolated {
                            self?.onLockedWake?()
                        }
                    }
                }
            )
            observers.append(observer)
        }

        let distributedNotificationCenter: DistributedNotificationCenter =
            DistributedNotificationCenter.default()
        let unlockObserver: NSObjectProtocol = distributedNotificationCenter.addObserver(
            forName: Notification.Name("com.apple.screenIsUnlocked"),
            object: nil,
            queue: .main,
            using: { [weak self] notification in
                print(notification.name.rawValue)
                MainActor.assumeIsolated {
                    self?.onUnlock?()
                }
            }
        )
        observers.append(unlockObserver)
    }
}
