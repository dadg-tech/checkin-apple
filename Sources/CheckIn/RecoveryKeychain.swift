import Foundation
import GarageCore

struct RecoveryKeychain: RecoveryKeyStore {
    private let keychain = GarageKeychain(service: "tech.dadg.CheckIn.Recovery")

    func save(_ key: String, for id: UUID) throws {
        do {
            try keychain.setData(Data(key.utf8), key: id.uuidString)
        } catch {
            throw failure(error)
        }
    }

    func key(for id: UUID) throws -> String {
        let data: Data?
        do {
            data = try keychain.getData(id.uuidString)
        } catch {
            throw failure(error)
        }
        guard let data, let key = String(data: data, encoding: .utf8) else {
            throw GarageError("Ключ этой копии недоступен.")
        }
        return key
    }

    func removeKey(for id: UUID) throws {
        do {
            try keychain.remove(id.uuidString)
        } catch {
            throw failure(error)
        }
    }

    private func failure(_ error: Error) -> GarageError {
        GarageError("Не удалось получить доступ к ключам в Связке ключей (\(GarageKeychain.errorCode(error))).")
    }
}
