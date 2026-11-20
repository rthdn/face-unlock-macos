import ApplicationServices
import OSLog

enum ScreenUnlocker {

    static func unlockScreen() {
        guard ScreenState.isLocked else {
            Logger.unlock.error("screen not locked, not typing")
            return
        }
        guard AXIsProcessTrusted() else {
            Logger.unlock.error("no Accessibility permission")
            return
        }
        // รู้แล้วว่ารหัสหมดอายุ: ไม่ตรวจซ้ำ ไม่พิมพ์ (ทั้งสองอย่างนับเป็น login ผิด)
        guard !PasswordStore.isSavedPasswordOutdated else {
            Logger.unlock.error("saved password is outdated, set it again in Settings → Password")
            return
        }

        let password: String

        do {
            guard let loadedPassword: String = try PasswordStore.load() else {
                Logger.unlock.error("no password set")
                return
            }
            password = loadedPassword
        } catch {
            Logger.unlock.error("password load failed: \(error.localizedDescription, privacy: .public)")
            return
        }
        // ตรวจกับรหัส login ก่อนพิมพ์ (เช่นเปลี่ยนรหัสเครื่องไปแล้ว)
        // ผิด → จำไว้ ไม่พิมพ์ / ตรวจไม่ได้ → พิมพ์ตามเดิม
        if PasswordVerifier.check(password) == .incorrect {
            PasswordStore.isSavedPasswordOutdated = true
            Logger.unlock.error("saved password does not match the login password, set it again in Settings → Password")
            return
        }
        typeText(password)
        pressReturn()
    }

    static func pressReturn() {
        guard
            let returnKeyDownEvent: CGEvent = CGEvent(
                keyboardEventSource: nil,
                virtualKey: 36,
                keyDown: true
            )
        else {
            return
        }
        returnKeyDownEvent.post(tap: .cghidEventTap)
        guard
            let returnKeyUpEvent: CGEvent = CGEvent(
                keyboardEventSource: nil,
                virtualKey: 36,
                keyDown: false
            )
        else {
            return
        }
        returnKeyUpEvent.post(tap: .cghidEventTap)
    }

    static func typeText(_ text: String) {
        for character: Character in text {
            let characterUnits: [UniChar] = Array(String(character).utf16)

            guard
                let keyDownEvent: CGEvent = CGEvent(
                    keyboardEventSource: nil,
                    virtualKey: 0,
                    keyDown: true
                )
            else {
                continue
            }
            keyDownEvent.keyboardSetUnicodeString(
                stringLength: characterUnits.count,
                unicodeString: characterUnits
            )
            keyDownEvent.post(tap: .cghidEventTap)

            guard
                let keyUpEvent: CGEvent = CGEvent(
                    keyboardEventSource: nil,
                    virtualKey: 0,
                    keyDown: false
                )
            else {
                continue
            }
            keyUpEvent.keyboardSetUnicodeString(
                stringLength: characterUnits.count,
                unicodeString: characterUnits
            )
            keyUpEvent.post(tap: .cghidEventTap)
        }
    }
}
