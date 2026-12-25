import AVFoundation
import SwiftUI

struct SettingsView: View {
    @Environment(Assistant.self) private var assistant
    @Environment(AppSettings.self) private var settings
    @State private var voices: [AVSpeechSynthesisVoice] = []
    @State private var problem: String?

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                Section("Namen") {
                    LabeledContent("Assistent") { TextField("Vega", text: $settings.assistantName).multilineTextAlignment(.trailing) }
                    LabeledContent("Dein Name") { TextField("Optional", text: $settings.userName).multilineTextAlignment(.trailing) }
                }.listRowBackground(Theme.plum)
                Section {
                    LabeledContent("Heimatort") { TextField("Standort verwenden", text: $settings.homeCity).multilineTextAlignment(.trailing) }
                } header: { Text("Wetter") } footer: { Text("Wetterdaten von Open-Meteo.com").foregroundStyle(Theme.dust) }
                    .listRowBackground(Theme.plum)
                Section {
                    Toggle("Antworten vorlesen", isOn: $settings.speakReplies)
                    Toggle("Nach der Antwort weiter zuhören", isOn: $settings.keepListening)
                    Picker("Stimme", selection: $settings.voiceID) {
                        Text("Beste verfügbare").tag("")
                        ForEach(voices, id: \.identifier) { v in Text(label(v)).tag(v.identifier) }
                    }
                    LabeledContent("Tempo") { Slider(value: $settings.speechRate, in: 0.4...0.62) { Text("Tempo") } }
                    Button("Stimme anhören") {
                        Task {
                            await assistant.speaker.speak("Guten Tag. Alle Systeme sind bereit.", voiceID: settings.voiceID, rate: settings.speechRate)
                            AudioSession.release()
                        }
                    }.disabled(assistant.phase != .idle)
                } header: { Text("Stimme") } footer: {
                    Text("Natürlichere Stimmen lädst du in den iPhone-Einstellungen unter Bedienungshilfen, Gesprochene Inhalte, Stimmen.").foregroundStyle(Theme.dust)
                }.listRowBackground(Theme.plum)
                Section {
                    Toggle("Tägliches Briefing", isOn: $settings.briefingEnabled)
                    if settings.briefingEnabled { DatePicker("Uhrzeit", selection: briefingTime, displayedComponents: .hourAndMinute) }
                } footer: {
                    Text("Du bekommst eine Mitteilung. Tippst du darauf, wird das Briefing vorgelesen.").foregroundStyle(Theme.dust)
                }.listRowBackground(Theme.plum)
                Section("KI") {
                    Label(Brain.problem ?? "Apple Intelligence ist bereit und läuft auf diesem iPhone.",
                          systemImage: Brain.problem == nil ? "checkmark.circle" : "exclamationmark.circle")
                }.listRowBackground(Theme.plum)
            }
            .nightList()
            .navigationTitle("Einstellungen")
            .onAppear { voices = Speaker.germanVoices }
            .onChange(of: settings.briefingEnabled) { schedule() }
            .onChange(of: settings.briefingMinutes) { schedule() }
            .onChange(of: settings.name) { assistant.newConversation() }
            .alert("Mitteilungen fehlen", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK") {}
            } message: { Text(problem ?? "") }
        }
    }

    private func label(_ v: AVSpeechSynthesisVoice) -> String {
        switch v.quality {
        case .premium: "\(v.name) (Premium)"
        case .enhanced: "\(v.name) (Erweitert)"
        default: v.name
        }
    }

    private var briefingTime: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: settings.briefingMinutes / 60, minute: settings.briefingMinutes % 60, second: 0, of: Date()) ?? Date()
        } set: {
            let c = Calendar.current.dateComponents([.hour, .minute], from: $0)
            settings.briefingMinutes = (c.hour ?? 7) * 60 + (c.minute ?? 0)
        }
    }

    private func schedule() {
        Task {
            do {
                try await Notifications.shared.scheduleBriefing(enabled: settings.briefingEnabled, minutes: settings.briefingMinutes, name: settings.name)
            } catch {
                settings.briefingEnabled = false
                problem = error.localizedDescription
            }
        }
    }
}
