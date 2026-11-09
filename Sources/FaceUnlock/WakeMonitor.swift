import AppKit

@MainActor
class WakeMonitor {

    var observers: [NSObjectProtocol] = []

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
                using: { notification in
                    print(notification.name.rawValue)
                }
            )
            observers.append(observer)
        }
    }
}
