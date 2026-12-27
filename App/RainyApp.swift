import RainyScreens
import SwiftUI

@main
struct RainyApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    #endif
    #if os(iOS)
    @State private var app = AppModel(service: "com.yexca.rainy", continuedTask: DownloadTask.shared) { $0.image }
    #else
    @State private var app = AppModel(service: "com.yexca.rainy") { $0.image }
    #endif
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                #if os(macOS)
                .frame(minWidth: 760, minHeight: 480)
                .onAppear { delegate.app = app }
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 1180, height: 760)
        #endif
        .commands { AppCommands(app: app) }
        .onChange(of: phase, initial: true) { follow(phase) }

        #if os(macOS)
        Settings {
            SettingsWindow()
                .environment(app)
                .frame(width: 520)
                .frame(minHeight: 420)
        }
        #endif
    }

    private func follow(_ phase: ScenePhase) {
        switch phase {
        case .active: app.enterForeground()
        #if os(iOS)
        case .background: BackgroundTime.run("Save") { await app.enterBackground() }
        #endif
        // A Mac app goes on behind other windows, and saves when it ends.
        default: break
        }
    }
}
