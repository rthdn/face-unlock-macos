import Foundation
import Security

enum PasswordStoreError: Error {
    case unexpectedStatus(OSStatus)
    case invalidPasswordData
}

enum PasswordStore {
    static let serviceName: String = "FaceUnlock"

    static func baseQuery() -> [String: Any] {
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: NSUserName(),
        ]
    }

    static func save(password: String) throws {
        let passwordData: Data = Data(password.utf8)

        let updateStatus: OSStatus = SecItemUpdate(
            baseQuery() as CFDictionary,
            [kSecValueData as String: passwordData] as CFDictionary
        )

        if updateStatus == errSecSuccess {
            return
        } else if updateStatus == errSecItemNotFound {
            var addQuery: [String: Any] = baseQuery()
            addQuery[kSecValueData as String] = passwordData
            let addStatus: OSStatus = SecItemAdd(addQuery as CFDictionary, nil)
            if addStatus != errSecSuccess {
                throw PasswordStoreError.unexpectedStatus(addStatus)
            }
        } else {
            throw PasswordStoreError.unexpectedStatus(updateStatus)
        }
    }

    /// มีรหัสเก็บไว้แล้วหรือยัง โดยไม่อ่านรหัสออกมา
    ///
    /// ไม่ใส่ `kSecReturnData`: ระบบบอกแค่ว่ามี item อยู่ ไม่คืนรหัส
    /// (ใช้ `load()` แค่เพื่อเช็กจะดึงรหัสจริงเข้าหน่วยความจำโดยไม่จำเป็น)
    static var isPasswordSet: Bool {
        var existenceQuery: [String: Any] = baseQuery()
        existenceQuery[kSecMatchLimit as String] = kSecMatchLimitOne
        let existenceStatus: OSStatus = SecItemCopyMatching(existenceQuery as CFDictionary, nil)
        return existenceStatus == errSecSuccess
    }

    static func load() throws -> String? {
        var loadQuery: [String: Any] = baseQuery()
        loadQuery[kSecReturnData as String] = true
        loadQuery[kSecMatchLimit as String] = kSecMatchLimitOne
        var loadedItem: AnyObject?
        let loadStatus: OSStatus = SecItemCopyMatching(
            loadQuery as CFDictionary,
            &loadedItem
        )

        if loadStatus == errSecItemNotFound {
            return nil
        } else if loadStatus != errSecSuccess {
            throw PasswordStoreError.unexpectedStatus(loadStatus)
        }

        guard let passwordData: Data = loadedItem as? Data,
            let password: String = String(
                data: passwordData,
                encoding: .utf8
            )
        else {
            throw PasswordStoreError.invalidPasswordData
        }

        return password
    }
}
