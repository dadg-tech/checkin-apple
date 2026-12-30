import Foundation
import HTTPTypes
import OpenAPIRuntime
import OpenAPIURLSession
import Synchronization

public actor ProAPI {
    public static let origin = URL(string: "https://drivein.dadg.ru")!
    public static let cookieName = "__Host-checkin_session"
    public static let customOriginDefaultsKey = "pro.customServerOrigin"

    public nonisolated let serverOrigin: URL

    public static func validatedOrigin(_ raw: String) throws -> URL {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return origin }
        guard let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              let host = components.host?.lowercased(), !host.isEmpty else {
            throw GarageError("Укажите корректный адрес сервера (например, https://garage.example.com).")
        }
        let isLocal = host == "localhost" || host == "127.0.0.1"
        guard scheme == "https" || (scheme == "http" && isLocal) else {
            throw GarageError("Поддерживается только HTTPS (или http://localhost для локального сервера).")
        }
        var clean = URLComponents()
        clean.scheme = scheme
        clean.host = host
        clean.port = components.port
        guard let url = clean.url else {
            throw GarageError("Не удалось разобрать адрес сервера.")
        }
        return url
    }

    public struct DossierLink: Decodable, Equatable, Sendable {
        public let path: String
    }

    public struct WorkshopLink: Decodable, Equatable, Sendable {
        public let path: String
        public let expiresAt: String?
    }

    public struct CalendarFeedState: Decodable, Equatable, Sendable {
        public let active: Bool
        public let createdAt: String?
        public let rotatedAt: String?
        public let path: String?
    }

    public struct User: Decodable, Sendable {
        public let id: Int64
        public let displayName: String
    }

    public struct Access: Decodable, Sendable {
        public let tier: String
        public let role: String?
        public let read_only: Bool?
        public let subscribe_url: String?
        public let tributeUrl: String?

        public var pro: Bool {
            tier == "club" || ["owner", "whitelist", "club_member"].contains(role ?? "")
        }
        public var writable: Bool { tier != "read_only" && read_only != true }
        public var canSubscribe: Bool { !(subscribe_url ?? tributeUrl ?? "").isEmpty }
    }

    public struct Session: Decodable, Sendable {
        public let user: User?
        public let access: Access?
        public let consentRequired: String?
    }

    public struct RemoteCar: Decodable, Identifiable, Equatable, Sendable {
        public let id: Int64
        public let name: String
        public let archivedAt: String?
        public let accessRole: String
        public let ownerDisplayName: String?
        public let writesAllowed: Bool

        public var owner: Bool { accessRole == "owner" }
        public var active: Bool { archivedAt == nil && (owner || accessRole == "editor") }
    }

    public struct Family: Decodable, Sendable {
        public let remaining: Int
        public let members: [Member]
        public let invites: [Invite]

        public struct Member: Decodable, Identifiable, Sendable {
            public let carId: Int64
            public let userId: Int64
            public let displayName: String
            public var id: Int64 { userId }
        }

        public struct Invite: Decodable, Identifiable, Sendable {
            public let id: Int64
            public let carId: Int64
            public let redeemedAt: String?
            public let revokedAt: String?
        }
    }

    public struct Failure: LocalizedError {
        public let status: Int
        public let code: String?
        public var errorDescription: String? {
            switch (status, code) {
            case (_, "reauth_required"): "Подтвердите вход ещё раз и повторите действие."
            case (_, "consent_required"): "Подтвердите согласие на странице входа."
            case (_, "family_limit"): "Достигнут лимит семейного доступа."
            case (_, "invite_invalid"), (_, "invite_revoked"): "Ссылка приглашения недействительна."
            case (401, _): "Сеанс завершён. Войдите снова."
            case (403, _): "Для этого действия недостаточно прав."
            case (404, _): "Автомобиль или запись больше недоступны."
            case (429, _): "Слишком много запросов. Повторите позже."
            default: "Сервер отклонил запрос (\(status))."
            }
        }
    }

    private struct History: Decodable {
        let year: String
        let availableYears: [String]
        var expenses: [Expense]
        var serviceLogs: [Log]
        var readings: [Reading]
    }

    private final class RejectRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private let sessions: ProSessions
    private let credentials: ProCredentialStore
    private let client: Client

    public init(cookie: HTTPCookie, origin: URL = ProAPI.origin) throws {
        try self.init(cookie: cookie, origin: origin, configuration: .ephemeral)
    }

    init(cookie: HTTPCookie, origin: URL = ProAPI.origin, configuration config: URLSessionConfiguration,
         sessions: ProSessions = .shared) throws {
        let host = origin.host?.lowercased()
        let isLocal = host == "localhost" || host == "127.0.0.1"
        let localCookie = isLocal && cookie.name == "checkin_session"
        let validTransport = origin.scheme == "https" || (origin.scheme == "http" && localCookie && !cookie.isSecure)
        guard validTransport, (localCookie || (cookie.name == Self.cookieName && cookie.isSecure)),
              cookie.domain.lowercased() == host, cookie.path == "/", !cookie.value.isEmpty,
              cookie.expiresDate.map({ $0 > .now }) ?? true else {
            throw GarageError("Сеанс Check-in недоступен. Войдите снова.")
        }
        self.serverOrigin = origin
        self.sessions = sessions
        let credentials = ProCredentialStore(cookie: cookie, origin: origin, sessions: sessions)
        self.credentials = credentials
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60
        let session = URLSession(configuration: config, delegate: RejectRedirect(), delegateQueue: nil)
        let transport = URLSessionTransport(configuration: .init(session: session))
        self.client = Client(serverURL: origin, transport: ProAPITransport(base: transport),
                             middlewares: [AuthMiddleware(store: credentials)])
    }

    public func signIn() async throws -> (session: Session, remembered: Bool) {
        let account = try await verifiedAccount(expected: nil)
        try Task.checkCancellation()
        guard let cookie = credentials.cookie(), let user = account.user else { throw Failure(status: 401, code: nil) }
        let remembered = await sessions.remember(cookie, origin: serverOrigin, userID: user.id)
        return (account, remembered)
    }

    func verifiedAccount(expected: Int64?) async throws -> Session {
        let status = try await loginStatus()
        if let consent = status.consentRequired, !consent.isEmpty { throw Failure(status: 403, code: "consent_required") }
        guard let user = status.user, expected == nil || expected == user.id else { throw Failure(status: 401, code: nil) }
        let account = try await account()
        if let consent = account.consentRequired, !consent.isEmpty { throw Failure(status: 403, code: "consent_required") }
        guard account.user?.id == user.id else { throw Failure(status: 401, code: nil) }
        return account
    }

    public func account() async throws -> Session {
        let output = try await unwrap { try await client.getMe(.init()) }
        switch output {
        case .ok(let response):
            return Self.session(try response.body.json)
        case .undocumented(let statusCode, _):
            throw Failure(status: statusCode, code: nil)
        }
    }

    public func loginStatus() async throws -> Session {
        let output = try await unwrap { try await client.getAuthSession(.init()) }
        switch output {
        case .ok(let response):
            return Self.session(try response.body.json)
        case .undocumented(let statusCode, _):
            throw Failure(status: statusCode, code: nil)
        }
    }

    public func cars() async throws -> [RemoteCar] {
        let output = try await unwrap { try await client.listCars(.init()) }
        switch output {
        case .ok(let response):
            return try response.body.json.cars.map(Self.remoteCar)
        case .undocumented(let statusCode, _):
            throw Failure(status: statusCode, code: nil)
        }
    }

    public func refresh() async throws -> Session {
        let output = try await unwrap { try await client.recheckAccess(.init()) }
        switch output {
        case .ok(let response):
            return Self.session(try response.body.json)
        case .undocumented(let statusCode, _):
            throw Failure(status: statusCode, code: nil)
        }
    }

    public func forget() async {
        guard let cookie = credentials.take() else { return }
        await sessions.forget(cookie, origin: serverOrigin)
    }

    public func logout() async throws {
        guard let cookie = credentials.cookie() else { return }
        await forget()
        _ = try await unwrap {
            try await ProAPITaskContext.$logoutCookie.withValue(cookie) {
                try await client.logout(.init())
            }
        }
    }

    public func family() async throws -> Family {
        let output = try await unwrap { try await client.getFamily(.init()) }
        switch output {
        case .ok(let response):
            return Self.family(try response.body.json)
        case .undocumented(let statusCode, _):
            throw Failure(status: statusCode, code: nil)
        }
    }

    public func issueInvite(car: Int64, key: UUID) async throws -> URL {
        let output = try await unwrap {
            try await client.issueInvite(.init(
                path: .init(carId: car),
                headers: .init(Idempotency_hyphen_Key: key.uuidString)
            ))
        }
        let issued: Components.Schemas.Issued
        switch output {
        case .ok(let response):
            issued = try response.body.json
        case .created(let response):
            issued = try response.body.json
        case .undocumented(let statusCode, _):
            throw Failure(status: statusCode, code: nil)
        }
        guard let url = URL(string: issued.url), url.scheme == "https", url.host == "t.me" else {
            throw GarageError("Сервер вернул неизвестную ссылку.")
        }
        return url
    }

    public func revokeInvite(_ id: Int64) async throws {
        _ = try await unwrap {
            try await client.revokeInvite(.init(path: .init(inviteId: id)))
        }
    }

    public func revokeMember(car: Int64, user: Int64) async throws {
        _ = try await unwrap {
            try await client.revokeMember(.init(path: .init(carId: car, userId: user)))
        }
    }

    public func redeem(_ code: String) async throws {
        _ = try await unwrap {
            try await client.redeemInvite(.init(body: .json(.init(code: code))))
        }
    }

    public func addCar(name: String) async throws -> RemoteCar {
        let output = try await unwrap {
            try await client.createCar(.init(body: .json(.init(name: name))))
        }
        let created: Components.Schemas.CreatedCar
        switch output {
        case .ok(let response):
            created = try response.body.json
        case .created(let response):
            created = try response.body.json
        case .undocumented(let statusCode, _):
            throw Failure(status: statusCode, code: nil)
        }
        return Self.remoteCar(created.car)
    }

    public func records(car: Int64) async throws -> [ProRemoteRecord] {
        var history = try await fetchHistory(car: car, year: nil)
        let years = history.availableYears
        guard years.isEmpty || (Set(years).count == years.count && years.contains(history.year)) else {
            throw GarageError("Проверьте доступные годы в истории автомобиля.")
        }
        for year in years where year != history.year {
            try Task.checkCancellation()
            guard year.utf8.count == 4, year.utf8.allSatisfy({ (48...57).contains($0) }) else {
                throw GarageError("Неизвестный год в истории автомобиля.")
            }
            let page = try await fetchHistory(car: car, year: year)
            guard page.year == year, page.availableYears == years else {
                throw GarageError("История изменилась. Обновите предпросмотр.")
            }
            history.expenses += page.expenses
            history.serviceLogs += page.serviceLogs
            history.readings += page.readings
        }
        let (expenseRows, workRows, mileageRows) = (history.expenses, history.serviceLogs, history.readings)
        let byExpense = Dictionary(grouping: workRows.compactMap(\.expenseId), by: { $0 })
        return expenseRows.filter { byExpense[$0.id] == nil }.map(\.record)
            + workRows.map { $0.record(sharedPayment: $0.expenseId.map { (byExpense[$0]?.count ?? 0) > 1 } ?? false) }
            + mileageRows.filter { $0.source == "manual" }.map(\.record)
    }

    private func fetchHistory(car: Int64, year: String?) async throws -> History {
        let output = try await unwrap {
            try await client.getHistory(.init(
                path: .init(carId: car),
                query: .init(year: year)
            ))
        }
        switch output {
        case .ok(let response):
            return Self.history(try response.body.json)
        case .undocumented(let statusCode, _):
            throw Failure(status: statusCode, code: nil)
        }
    }

    public func create(car: Int64, upload: ProUpload, ledgerCurrency: LedgerCurrency = .rub) async throws -> ProRemoteRecord {
        let body = try upload.record.payload(ledgerCurrency: ledgerCurrency)
        let key = "apple-v1-\(upload.localID.uuidString.lowercased())"
        switch upload.record.route {
        case .expense:
            let input = try JSONDecoder().decode(Components.Schemas.ExpenseInput.self, from: body)
            let output = try await unwrap {
                try await client.createExpense(.init(
                    path: .init(carId: car),
                    headers: .init(Idempotency_hyphen_Key: key),
                    body: .json(input)
                ))
            }
            let created: Components.Schemas.Expense
            switch output {
            case .ok(let response):
                created = try response.body.json
            case .created(let response):
                created = try response.body.json
            case .undocumented(let statusCode, _):
                throw Failure(status: statusCode, code: nil)
            }
            return Self.expense(created).record
        case .service:
            let input = try JSONDecoder().decode(Components.Schemas.ServiceLogInput.self, from: body)
            let output = try await unwrap {
                try await client.createServiceLog(.init(
                    path: .init(carId: car),
                    headers: .init(Idempotency_hyphen_Key: key),
                    body: .json(input)
                ))
            }
            let created: Components.Schemas.LogResult
            switch output {
            case .ok(let response):
                created = try response.body.json
            case .created(let response):
                created = try response.body.json
            case .undocumented(let statusCode, _):
                throw Failure(status: statusCode, code: nil)
            }
            return Self.log(created.log).record()
        case .mileage:
            let input = try JSONDecoder().decode(Components.Schemas.OdometerReadingInput.self, from: body)
            let output = try await unwrap {
                try await client.createOdometerReading(.init(
                    path: .init(carId: car),
                    headers: .init(Idempotency_hyphen_Key: key),
                    body: .json(input)
                ))
            }
            let created: Components.Schemas.ReadingResult
            switch output {
            case .ok(let response):
                created = try response.body.json
            case .created(let response):
                created = try response.body.json
            case .undocumented(let statusCode, _):
                throw Failure(status: statusCode, code: nil)
            }
            return Self.reading(created.reading).record
        }
    }

    public func deleteRecord(car: Int64, route: ProRecord.Route, id: Int64) async throws {
        switch route {
        case .mileage:
            throw GarageError("Сервер не поддерживает удаление ручных показаний одометра.")
        case .expense:
            _ = try await unwrap {
                try await client.deleteExpense(.init(path: .init(carId: car, recordId: id)))
            }
        case .service:
            _ = try await unwrap {
                try await client.deleteServiceLog(.init(path: .init(carId: car, recordId: id)))
            }
        }
    }

    public func uploadAttachment(car: Int64, route: ProRecord.Route, id: Int64, localID: UUID, data: Data) async throws {
        try Task.checkCancellation()
        let targetField: String
        switch route {
        case .expense: targetField = "expenseId"
        case .service: targetField = "serviceLogId"
        case .mileage: throw GarageError("Вложения не поддерживаются для показаний одометра.")
        }
        let (mimeType, ext) = Self.detectAttachmentType(data)
        let namePart = MultipartRawPart(
            name: targetField,
            headerFields: [:],
            body: HTTPBody(Data("\(id)".utf8))
        )
        let filePart = MultipartRawPart(
            name: "file",
            filename: "receipt.\(ext)",
            headerFields: [.contentType: mimeType],
            body: HTTPBody(data)
        )
        let body: MultipartBody<Operations.createAttachment.Input.Body.multipartFormPayload> = [
            .undocumented(namePart),
            .undocumented(filePart)
        ]
        _ = try await unwrap {
            try await client.createAttachment(.init(
                path: .init(carId: car),
                headers: .init(Idempotency_hyphen_Key: "apple-att-v1-\(localID.uuidString.lowercased())"),
                body: .multipartForm(body)
            ))
        }
    }

    private static func detectAttachmentType(_ data: Data) -> (mime: String, ext: String) {
        let b = [UInt8](data.prefix(12))
        if b.count >= 8, b[0] == 0x89, b[1] == 0x50, b[2] == 0x4E, b[3] == 0x47 {
            return ("image/png", "png")
        }
        if b.count >= 12, b[0] == 0x52, b[1] == 0x49, b[2] == 0x46, b[3] == 0x46,
           b[8] == 0x57, b[9] == 0x45, b[10] == 0x42, b[11] == 0x50 {
            return ("image/webp", "webp")
        }
        if b.count >= 4, b[0] == 0x25, b[1] == 0x50, b[2] == 0x44, b[3] == 0x46 {
            return ("application/pdf", "pdf")
        }
        return ("image/jpeg", "jpg")
    }

    public func shareDossier(car: Int64, includeCosts: Bool) async throws -> URL {
        let output = try await unwrap {
            try await client.createServiceBookShare(.init(
                path: .init(carId: car),
                body: .json(.init(hideAmounts: !includeCosts))
            ))
        }
        let link: Components.Schemas.DossierLink
        switch output {
        case .ok(let response):
            link = try response.body.json
        case .created(let response):
            link = try response.body.json
        case .undocumented(let statusCode, _):
            throw Failure(status: statusCode, code: nil)
        }
        let res = DossierLink(path: link.path)
        guard let url = URL(string: res.path, relativeTo: serverOrigin)?.absoluteURL else {
            throw GarageError("Сервер вернул некорректную ссылку досье.")
        }
        return url
    }

    public func revokeDossier(car: Int64) async throws {
        _ = try await unwrap {
            try await client.deleteServiceBookShare(.init(path: .init(carId: car)))
        }
    }

    public func createWorkshopLink(car: Int64) async throws -> (url: URL, expiresAt: String?) {
        let output = try await unwrap {
            try await client.createWorkshopLink(.init(
                path: .init(carId: car),
                body: .json(.init())
            ))
        }
        let link: Components.Schemas.WorkshopLink
        switch output {
        case .ok(let response):
            link = try response.body.json
        case .created(let response):
            link = try response.body.json
        case .undocumented(let statusCode, _):
            throw Failure(status: statusCode, code: nil)
        }
        let res = WorkshopLink(path: link.path, expiresAt: link.expiresAt)
        guard let url = URL(string: res.path, relativeTo: serverOrigin)?.absoluteURL else {
            throw GarageError("Сервер вернул некорректную ссылку для СТО.")
        }
        return (url, res.expiresAt)
    }

    public func revokeWorkshopLink(car: Int64) async throws {
        _ = try await unwrap {
            try await client.deleteWorkshopLink(.init(path: .init(carId: car)))
        }
    }

    public func calendarFeedState() async throws -> CalendarFeedState {
        let output = try await unwrap { try await client.getCalendarFeed(.init()) }
        switch output {
        case .ok(let response):
            return Self.calendarFeedState(try response.body.json)
        case .undocumented(let statusCode, _):
            throw Failure(status: statusCode, code: nil)
        }
    }

    public func createOrRotateCalendarFeed() async throws -> URL {
        let output = try await unwrap { try await client.createCalendarFeed(.init()) }
        let feed: Components.Schemas.CalendarFeedState
        switch output {
        case .ok(let response):
            feed = try response.body.json
        case .created(let response):
            feed = try response.body.json
        case .undocumented(let statusCode, _):
            throw Failure(status: statusCode, code: nil)
        }
        let res = Self.calendarFeedState(feed)
        guard let path = res.path, let url = URL(string: path, relativeTo: serverOrigin)?.absoluteURL else {
            throw GarageError("Сервер не вернул адрес iCal-подписки.")
        }
        return url
    }

    public func revokeCalendarFeed() async throws {
        _ = try await unwrap { try await client.deleteCalendarFeed(.init()) }
    }

    private func unwrap<T>(_ operation: () async throws -> T) async throws -> T {
        do {
            return try await operation()
        } catch let error as ClientError {
            throw error.underlyingError
        }
    }

    private static func session(_ value: Components.Schemas.Session) -> Session {
        Session(
            user: value.user.map { User(id: $0.id, displayName: $0.displayName) },
            access: value.access.map {
                Access(tier: $0.tier, role: $0.role, read_only: $0.read_only,
                       subscribe_url: $0.subscribe_url, tributeUrl: $0.tributeUrl)
            },
            consentRequired: value.consentRequired
        )
    }

    private static func remoteCar(_ value: Components.Schemas.RemoteCar) -> RemoteCar {
        RemoteCar(
            id: value.id,
            name: value.name,
            archivedAt: value.archivedAt,
            accessRole: value.accessRole,
            ownerDisplayName: value.ownerDisplayName,
            writesAllowed: value.writesAllowed
        )
    }

    private static func family(_ value: Components.Schemas.Family) -> Family {
        Family(
            remaining: value.remaining,
            members: value.members.map {
                Family.Member(carId: $0.carId, userId: $0.userId, displayName: $0.displayName)
            },
            invites: value.invites.map {
                Family.Invite(id: $0.id, carId: $0.carId, redeemedAt: $0.redeemedAt, revokedAt: $0.revokedAt)
            }
        )
    }

    private static func history(_ value: Components.Schemas.History) -> History {
        History(
            year: value.year,
            availableYears: value.availableYears,
            expenses: value.expenses.map(Self.expense),
            serviceLogs: value.serviceLogs.map(Self.log),
            readings: value.readings.map(Self.reading)
        )
    }

    private static func calendarFeedState(_ value: Components.Schemas.CalendarFeedState) -> CalendarFeedState {
        CalendarFeedState(
            active: value.active,
            createdAt: value.createdAt,
            rotatedAt: value.rotatedAt,
            path: value.path
        )
    }

    private static func expense(_ value: Components.Schemas.Expense) -> Expense {
        Expense(
            id: value.id,
            date: value.date,
            datePrecision: value.datePrecision,
            category: value.category,
            subcategory: value.subcategory,
            amountKopecks: value.amountKopecks,
            odometerKm: value.odometerKm,
            liters: value.liters,
            isFullTank: value.isFullTank,
            isRefund: value.isRefund,
            missedPrevious: value.missedPrevious,
            comment: value.comment,
            attachmentCount: value.attachmentCount,
            updatedAt: value.updatedAt
        )
    }

    private static func log(_ value: Components.Schemas.Log) -> Log {
        Log(
            id: value.id,
            kind: value.kind,
            title: value.title,
            doneDate: value.doneDate,
            amountKopecks: value.amountKopecks,
            odometerKm: value.odometerKm,
            comment: value.comment,
            expenseId: value.expenseId,
            attachmentCount: value.attachmentCount,
            updatedAt: value.updatedAt
        )
    }

    private static func reading(_ value: Components.Schemas.Reading) -> Reading {
        Reading(
            id: value.id,
            odometerKm: value.odometerKm,
            recordedDate: value.recordedDate,
            source: value.source,
            createdAt: value.createdAt
        )
    }
}

private enum ProAPITaskContext {
    @TaskLocal static var logoutCookie: HTTPCookie?
}

private struct ProAPIErrorBody: Decodable {
    struct Detail: Decodable { let code: String }
    let error: Detail
}

private func proAPIClientError(_ error: any Error, operationID: String) -> ClientError {
    ClientError(operationID: operationID, operationInput: "", causeDescription: "\(error)", underlyingError: error)
}

private final class ProCredentialStore: @unchecked Sendable {
    let sessions: ProSessions
    let serverOrigin: URL
    private let current: Mutex<HTTPCookie?>

    init(cookie: HTTPCookie, origin: URL, sessions: ProSessions) {
        self.sessions = sessions
        self.serverOrigin = origin
        self.current = Mutex(cookie)
    }

    func cookie() -> HTTPCookie? {
        current.withLock { $0 }
    }

    func renewIfMatching(sent: HTTPCookie, next: HTTPCookie) -> Bool {
        current.withLock {
            guard let value = $0, value == sent else { return false }
            $0 = next
            return true
        }
    }

    func take() -> HTTPCookie? {
        current.withLock {
            let value = $0
            $0 = nil
            return value
        }
    }
}

private struct ProAPITransport: ClientTransport {
    let base: URLSessionTransport

    func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws
        -> (HTTPResponse, HTTPBody?) {
        do {
            return try await base.send(request, body: body, baseURL: baseURL, operationID: operationID)
        } catch let error as ClientError {
            throw error
        } catch {
            throw proAPIClientError(error, operationID: operationID)
        }
    }
}

private struct AuthMiddleware: ClientMiddleware {
    let store: ProCredentialStore

    func intercept(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String,
        next: @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        try Task.checkCancellation()
        var request = request
        request.headerFields[.accept] = "application/json"
        let logoutCookie = ProAPITaskContext.logoutCookie
        let credential: HTTPCookie
        if let logoutCookie {
            credential = logoutCookie
        } else {
            guard let active = store.cookie(), active.expiresDate.map({ $0 > .now }) ?? true else {
                await forget()
                throw ProAPI.Failure(status: 401, code: nil)
            }
            credential = active
        }
        request.headerFields[.cookie] = HTTPCookie.requestHeaderFields(with: [credential])["Cookie"]
        let (response, responseBody) = try await next(request, body, baseURL)
        do {
            var data = Data()
            if let responseBody {
                for try await chunk in responseBody {
                    data.append(contentsOf: chunk)
                }
            }
            try Task.checkCancellation()
            let collected: HTTPBody? = responseBody == nil ? nil : HTTPBody(data)
            if logoutCookie == nil {
                if response.status.code == 401 {
                    await forget()
                } else if let header = response.headerFields[.setCookie] {
                    try await receiveCookie(header, for: credential)
                }
                guard store.cookie() != nil else {
                    throw ProAPI.Failure(status: 401, code: nil)
                }
            }
            guard (200..<300).contains(response.status.code) else {
                throw ProAPI.Failure(status: response.status.code,
                                     code: errorCode(from: data))
            }
            return (response, collected)
        } catch let error as CancellationError {
            throw error
        } catch let error as ClientError {
            throw error
        } catch {
            throw proAPIClientError(error, operationID: operationID)
        }
    }

    private func forget() async {
        guard let cookie = store.take() else { return }
        await store.sessions.forget(cookie, origin: store.serverOrigin)
    }

    private func receiveCookie(_ header: String, for sent: HTTPCookie) async throws {
        let cookies = HTTPCookie.cookies(withResponseHeaderFields: ["Set-Cookie": header], for: store.serverOrigin)
        guard let next = cookies.first(where: { $0.name == sent.name }) else { return }
        guard next.domain.lowercased() == store.serverOrigin.host?.lowercased(), next.path == "/",
              next.value == sent.value, (!sent.isSecure || next.isSecure), (!sent.isHTTPOnly || next.isHTTPOnly),
              next.expiresDate.map({ $0 > .now }) ?? false else {
            await forget()
            throw ProAPI.Failure(status: 401, code: nil)
        }
        guard store.renewIfMatching(sent: sent, next: next) else { return }
        await store.sessions.renew(next, origin: store.serverOrigin)
    }

    private func errorCode(from data: Data) -> String? {
        (try? JSONDecoder().decode(ProAPIErrorBody.self, from: data))?.error.code
    }
}

private struct Expense: Decodable {
    let id: Int64
    let date: String
    let datePrecision: String?
    let category: String
    let subcategory: String?
    let amountKopecks: Int64
    let odometerKm: Int?
    let liters: Double?
    let isFullTank: Bool
    let isRefund: Bool?
    let missedPrevious: Bool
    let comment: String
    let attachmentCount: Int
    let updatedAt: String

    var record: ProRemoteRecord {
        .init(id: id, record: .init(route: .expense, day: date, category: category,
                                    title: subcategory.flatMap { $0.isEmpty ? nil : $0 } ?? category,
                                    amount: isRefund == true && amountKopecks > 0 ? -amountKopecks : amountKopecks, km: odometerKm,
                                    ml: liters.flatMap { Int(exactly: ($0 * 1000).rounded()) },
                                    note: comment, full: category == "fuel" && isFullTank, missed: category == "fuel" && missedPrevious),
              revision: updatedAt, attachments: attachmentCount, supported: datePrecision != "month")
    }
}

private struct Log: Decodable {
    let id: Int64
    let kind: String
    let title: String
    let doneDate: String
    let amountKopecks: Int64?
    let odometerKm: Int?
    let comment: String
    let expenseId: Int64?
    let attachmentCount: Int
    let updatedAt: String

    func record(sharedPayment: Bool = false) -> ProRemoteRecord {
        .init(id: id, record: .init(route: .service, day: doneDate, category: "", title: title,
                                    amount: amountKopecks ?? 0, km: odometerKm, note: comment),
              revision: updatedAt, attachments: attachmentCount, supported: kind != "document" && !sharedPayment,
              companionExpense: expenseId)
    }
}

private struct Reading: Decodable {
    let id: Int64
    let odometerKm: Int
    let recordedDate: String
    let source: String
    let createdAt: String

    var record: ProRemoteRecord {
        .init(id: id, record: .init(route: .mileage, day: recordedDate, category: "", title: "Пробег",
                                    km: odometerKm),
              revision: createdAt, attachments: 0, supported: true)
    }
}
