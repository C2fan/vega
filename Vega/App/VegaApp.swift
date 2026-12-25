import SwiftUI
import UserNotifications

@main
struct VegaApp: App {
    @State private var assistant = Assistant()

    init() { UNUserNotificationCenter.current().delegate = Notifications.shared }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(assistant)
                .environment(AppSettings.shared)
                .preferredColorScheme(.dark)
                .tint(Theme.ember)
        }
    }
}

struct RootView: View {
    enum Page { case talk, today, home, settings }
    @Environment(Assistant.self) private var assistant
    @Environment(\.scenePhase) private var scenePhase
    @State private var page = Page.talk

    var body: some View {
        TabView(selection: $page) {
            Tab("Sprechen", systemImage: "waveform", value: Page.talk) { TalkView() }
            Tab("Heute", systemImage: "sun.horizon", value: Page.today) { TodayView() }
            Tab("Zuhause", systemImage: "house", value: Page.home) { HomeView() }
            Tab("Einstellungen", systemImage: "slider.horizontal.3", value: Page.settings) { SettingsView() }
        }
        .onChange(of: Launch.shared.request, initial: true) { handleLaunch() }
        .onChange(of: scenePhase) { _, new in
            if new == .active { handleLaunch() }
            // Im Hintergrund wird nie zugehört.
            if new == .background, assistant.phase == .listening { assistant.stop() }
        }
    }

    private func handleLaunch() {
        guard scenePhase == .active, let request = Launch.shared.request else { return }
        Launch.shared.request = nil
        page = .talk
        switch request {
        case .listen: assistant.listen()
        case .briefing: assistant.send("Briefing")
        }
    }
}
