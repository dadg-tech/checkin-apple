import Foundation
@preconcurrency import KeychainAccess
import Security

public struct GarageKeychain: Sendable {
    private let service: String

    public init(service: String) {
        self.service = service
    }

    private var keychain: Keychain {
        let base = Keychain(service: service).synchronizable(false)
        #if os(iOS)
        return base.accessibility(.whenUnlockedThisDeviceOnly)
        #else
        return base
        #endif
    }

    public func getData(_ key: String) throws -> Data? {
        try keychain.getData(key, ignoringAttributeSynchronizable: false)
    }

    public func setData(_ data: Data, key: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecAttrSynchronizable as String: false
        ]
        let attributes: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        switch status {
        case errSecSuccess:
            return
        case errSecItemNotFound:
            try keychain.set(data, key: key, ignoringAttributeSynchronizable: false)
        default:
            throw Status(status: status)
        }
    }

    public func getString(_ key: String) throws -> String? {
        try keychain.getString(key, ignoringAttributeSynchronizable: false)
    }

    public func setString(_ value: String, key: String) throws {
        try setData(Data(value.utf8), key: key)
    }

    public func remove(_ key: String) throws {
        try keychain.remove(key, ignoringAttributeSynchronizable: false)
    }

    public static func errorCode(_ error: Error) -> Int32 {
        (error as? Status)?.rawValue ?? 0
    }
}
