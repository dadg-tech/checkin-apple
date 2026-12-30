import Foundation

protocol ProSessionStore: Sendable {
    func read() throws -> Data?
    func replace(_ data: Data) throws
    func clear()
}

private struct ProKeychain: ProSessionStore {
    private let enabled = "pro.rememberedSession"
    private let keychain = GarageKeychain(service: "tech.dadg.CheckIn.Pro")

    func read() throws -> Data? {
        guard UserDefaults.standard.bool(forKey: enabled) else { return nil }
        do {
            return try keychain.getData("current")
        } catch {
            throw GarageError("Связка ключей Check-in Pro недоступна.")
        }
    }

    func replace(_ data: Data) throws {
        do {
            try keychain.setData(data, key: "current")
        } catch {
            throw GarageError("Связка ключей Check-in Pro недоступна.")
        }
        UserDefaults.standard.set(true, forKey: enabled)
    }

    func clear() {
        // Block restoration even if the Keychain is locked during sign-out.
        UserDefaults.standard.removeObject(forKey: enabled)
        try? keychain.remove("current")
    }
}

public actor ProSessions {
    public static let shared = ProSessions(store: ProKeychain())

    private struct Saved: Codable {
        let origin: URL
        let userID: Int64
        let value: String
        let expiresAt: Date
    }

    private let store: any ProSessionStore
    private var current: Saved?

    init(store: any ProSessionStore) { self.store = store }

    public func forgetSavedSession() {
        current = nil
        store.clear()
    }

    public func restore(origin: URL) async throws -> (api: ProAPI, session: ProAPI.Session)? {
        try await restore(origin: origin, configuration: .ephemeral)
    }

    func restore(origin: URL, configuration: URLSessionConfiguration,
                 now: Date = .now) async throws -> (api: ProAPI, session: ProAPI.Session)? {
        guard origin.scheme == "https", let host = origin.host, let data = try store.read() else { return nil }
        guard let saved = try? JSONDecoder().decode(Saved.self, from: data) else {
            forgetSavedSession()
            return nil
        }
        guard saved.origin == origin else { return nil }
        guard saved.expiresAt > now, !saved.value.isEmpty, let cookie = HTTPCookie(properties: [
            .name: ProAPI.cookieName, .value: saved.value, .path: "/", .domain: host,
            .expires: saved.expiresAt, .secure: "TRUE", HTTPCookiePropertyKey("HttpOnly"): "TRUE"
        ]) else {
            forgetSavedSession()
            return nil
        }
        current = saved
        let api = try ProAPI(cookie: cookie, origin: origin, configuration: configuration, sessions: self)
        do {
            let account = try await api.verifiedAccount(expected: saved.userID)
            guard matches(cookie, origin: origin) else { return nil }
            return (api, account)
        } catch let error as ProAPI.Failure where error.status == 401 || error.code == "consent_required" {
            forget(cookie, origin: origin)
            return nil
        }
    }

    func remember(_ cookie: HTTPCookie, origin: URL, userID: Int64) -> Bool {
        guard origin.scheme == "https", cookie.name == ProAPI.cookieName, cookie.isSecure,
              cookie.isHTTPOnly, let expiry = cookie.expiresDate, expiry > .now else {
            forgetSavedSession()
            return false
        }
        let saved = Saved(origin: origin, userID: userID, value: cookie.value, expiresAt: expiry)
        do {
            try store.replace(JSONEncoder().encode(saved))
            current = saved
            return true
        } catch {
            forgetSavedSession()
            return false
        }
    }

    func renew(_ cookie: HTTPCookie, origin: URL) {
        guard let current, matches(cookie, origin: origin), current.expiresAt != cookie.expiresDate else { return }
        _ = remember(cookie, origin: origin, userID: current.userID)
    }

    func forget(_ cookie: HTTPCookie, origin: URL) {
        if matches(cookie, origin: origin) { forgetSavedSession() }
    }

    private func matches(_ cookie: HTTPCookie, origin: URL) -> Bool {
        current?.origin == origin && current?.value == cookie.value
    }
}
