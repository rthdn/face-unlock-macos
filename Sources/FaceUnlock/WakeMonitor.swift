import AppKit

@MainActor
class WakeMonitor {

    var observers: [NSObjectProtocol] = []
    var onLockedWake: (() -> Void)?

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
    }
}
