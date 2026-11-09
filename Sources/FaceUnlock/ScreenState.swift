import AppKit

enum ScreenState {
    static var isLocked: Bool {
        let sessionDictionary: [String: Any]? = CGSessionCopyCurrentDictionary() as? [String: Any]
        let isScreenLockedValue: Bool? = sessionDictionary?["CGSSessionScreenIsLocked"] as? Bool
        return isScreenLockedValue ?? false
    }
}
