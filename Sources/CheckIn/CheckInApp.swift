import Defaults
import LocalAuthentication
import SwiftUI

@main
struct CheckInApp: App {
    #if os(macOS)
    @Default(.showQuickMenu) private var showQuickMenu
    #endif
    #if os(macOS) && canImport(Sparkle) && !APP_STORE
    @StateObject private var updater = AppUpdater()
    #endif
    init() {
        #if os(iOS)
        TripWatchInbox.shared.activate()
        #endif
        #if DEBUG && os(macOS)
        if CommandLine.arguments.contains("--visual-check") {
            Task { @MainActor in
                do { try await visualCheck(Garage()); exit(0) }
                catch { print(error); exit(1) }
            }
        }
        #endif
    }
    var body: some Scene {
        #if os(macOS)
        Window("Check-in", id: "garage") { AccessView() }
            .windowStyle(.hiddenTitleBar)
            .defaultSize(width: 1200, height: 776)
            #if os(macOS) && canImport(Sparkle) && !APP_STORE
            .commands {
                CommandGroup(after: .appInfo) {
                    Button("Проверить обновления…") { updater.checkForUpdates() }
                        .disabled(!updater.canCheckForUpdates)
                }
            }
            #endif
        MenuBarExtra("Check-in", systemImage: "car.side.fill", isInserted: $showQuickMenu) {
            CaptureMenu()
        }.menuBarExtraStyle(.window)
        #else
        WindowGroup { AccessView() }
        #endif
    }
}

struct AccessView: View {
    @State private var garage = Garage()
    @Default(.requireUnlock) private var requireUnlock
    @Environment(\.scenePhase) private var phase
    @State private var authorized = false
    @State private var reason: String?
    var body: some View {
        Group {
            if requireUnlock && !authorized {
                ContentUnavailableView {
                    Label("Garage locked", systemImage: "lock.fill")
                } description: { Text(reason ?? "Подтвердите личность для входа.") }
                actions: {
                    Button("Unlock") {
                        Task {
                            do { authorized = try await authenticate() }
                            catch { reason = error.localizedDescription }
                        }
                    }.buttonStyle(.borderedProminent)
                }
            } else {
                RootView(garage: garage)
                    #if os(iOS)
                    .tripWatchReview(garage: garage)
                    #endif
            }
        }
        .onChange(of: phase) { _, phase in
            if phase == .background {
                if requireUnlock { garage.proTask?.cancel() }
                authorized = false
            }
        }
        .onChange(of: requireUnlock) { _, enabled in authorized = enabled }
    }
}

func authenticate() async throws -> Bool {
    try await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Войти в гараж Check-in")
}
