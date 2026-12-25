import SwiftUI

struct HomeView: View {
    @Environment(Assistant.self) private var assistant
    @Environment(AppSettings.self) private var settings
    @State private var newShortcut = ""
    @State private var problem: String?

    private var home: HomeService { assistant.hub.home }

    var body: some View {
        NavigationStack {
            List {
                if settings.homeEnabled { appleHome } else { connect }
                shortcuts
            }
            .nightList()
            .navigationTitle("Zuhause")
            .task(id: home.devices.count) { await home.refreshStates() }
            .refreshable { await home.refreshStates() }
            .alert("Das hat nicht geklappt", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK") {}
            } message: { Text(problem ?? "") }
        }
    }

    private var connect: some View {
        Section {
            Button("Apple Home verbinden") {
                settings.homeEnabled = true
                home.start()
            }
        } footer: {
            Text("Steuert Lampen, Steckdosen, Heizung und Szenen. Schlösser und Tore bleiben außen vor.").foregroundStyle(Theme.dust)
        }
        .listRowBackground(Theme.plum)
    }

    @ViewBuilder private var appleHome: some View {
        if home.devices.isEmpty {
            Section {
                Text(home.loaded && home.authorized ? "In Apple Home sind keine steuerbaren Geräte."
                     : "Apple Home antwortet nicht. Prüf die Erlaubnis in den iPhone-Einstellungen. Fehlt sie dort ganz, hat das Installationsprogramm die HomeKit-Freigabe entfernt. Nimm dann Kurzbefehle.")
                    .foregroundStyle(Theme.dust)
                Button("Verbindung trennen") { settings.homeEnabled = false }
            }.listRowBackground(Theme.plum)
        }
        ForEach(rooms, id: \.self) { room in
            Section(room) {
                ForEach(home.devices.filter { $0.room == room }) { device in row(device) }
            }.listRowBackground(Theme.plum)
        }
        if !home.scenes.isEmpty {
            Section("Szenen") {
                ForEach(home.scenes, id: \.self) { name in
                    Button(name) {
                        Task { do { _ = try await home.runScene(name) } catch { problem = "Die Szene \(name) ließ sich nicht starten." } }
                    }
                }
            }.listRowBackground(Theme.plum)
        }
    }

    private var rooms: [String] { Array(Set(home.devices.map(\.room))).sorted() }

    @ViewBuilder private func row(_ device: HomeDevice) -> some View {
        if device.kind == .thermostat {
            Label(device.name, systemImage: "thermometer.medium")
        } else {
            Toggle(isOn: Binding(get: { home.isOn[device.id] ?? false }, set: { on in
                Task {
                    let result = await home.perform(on ? .on : .off, on: [device])
                    if !result.failed.isEmpty { problem = "\(device.name) reagiert nicht." }
                }
            })) {
                Label(device.name, systemImage: device.kind == .light ? "lightbulb" : "powerplug")
            }
        }
    }

    private var shortcuts: some View {
        Section {
            ForEach(settings.shortcuts, id: \.self) { name in
                Button(name) {
                    Task {
                        let answer = await assistant.hub.shortcut(name)
                        if !answer.contains("gestartet") { problem = answer }
                    }
                }
            }
            .onDelete { settings.shortcuts.remove(atOffsets: $0) }
            HStack {
                TextField("Name des Kurzbefehls", text: $newShortcut).onSubmit(add)
                Button("Hinzufügen", action: add).disabled(newShortcut.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        } header: { Text("Kurzbefehle") } footer: {
            Text("Leg in der App Kurzbefehle zum Beispiel „Licht aus“ an und trag hier genau denselben Namen ein. Sagst du dann „Licht aus“, wird er gestartet.")
                .foregroundStyle(Theme.dust)
        }
        .listRowBackground(Theme.plum)
    }

    private func add() {
        let name = newShortcut.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !settings.shortcuts.contains(name) else { return }
        settings.shortcuts.append(name)
        newShortcut = ""
    }
}
