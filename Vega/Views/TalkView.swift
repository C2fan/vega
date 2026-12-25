import SwiftUI

struct TalkView: View {
    @Environment(Assistant.self) private var assistant
    @Environment(AppSettings.self) private var settings
    @State private var draft = ""
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !typing {
                    Button { assistant.toggle() } label: {
                        StarField(phase: assistant.phase, level: assistant.listener.level)
                            .frame(maxWidth: .infinity)
                            .frame(height: assistant.messages.isEmpty ? 300 : 200)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(actionLabel)
                    .sensoryFeedback(.impact, trigger: assistant.phase == .listening)
                    Text(status)
                        .font(.subheadline)
                        .foregroundStyle(Theme.dust)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                        .padding(.bottom, 12)
                }
                if assistant.messages.isEmpty { suggestions } else { transcript }
                inputBar
            }
            .animation(.smooth, value: assistant.messages.isEmpty)
            .background(Theme.night)
            .navigationTitle(settings.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !assistant.messages.isEmpty {
                    Button("Neues Gespräch", systemImage: "square.and.pencil") { assistant.newConversation() }
                }
            }
        }
    }

    private var status: String {
        switch assistant.phase {
        case .idle: "Zum Sprechen antippen"
        case .listening: assistant.listener.partial.isEmpty ? "Ich höre zu" : assistant.listener.partial
        case .thinking: "Einen Moment"
        case .speaking: "Zum Unterbrechen antippen"
        }
    }

    private var actionLabel: String {
        switch assistant.phase {
        case .idle: "Sprechen"
        case .listening: "Fertig gesprochen"
        case .thinking, .speaking: "Unterbrechen"
        }
    }

    private var suggestions: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(["Gib mir mein Briefing", "Wie wird das Wetter morgen?", "Erinnere mich in 20 Minuten an die Wäsche",
                         "Termin Werkstatt am Montag um 10 Uhr", "Erzähl mir etwas über Bochum"], id: \.self) { text in
                    Button { assistant.send(text) } label: {
                        Text(text)
                            .font(.system(.title3, design: .serif))
                            .foregroundStyle(Theme.sand)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 13)
                    }
                    Divider().overlay(Theme.plum)
                }
                if let problem = Brain.problem {
                    Text(problem).font(.footnote).foregroundStyle(Theme.dust).padding(.top, 16)
                }
            }
            .padding(.horizontal, 24)
        }
    }

    private var transcript: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                ForEach(assistant.messages) { message in
                    if message.fromUser {
                        Text(message.text)
                            .foregroundStyle(Theme.sand)
                            .padding(.horizontal, 14).padding(.vertical, 9)
                            .background(Theme.plum, in: .rect(cornerRadius: 16))
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .padding(.leading, 48)
                    } else {
                        Text(message.text)
                            .font(.system(.title3, design: .serif))
                            .foregroundStyle(Theme.sand)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 8)
        }
        .defaultScrollAnchor(.bottom)
        .scrollDismissesKeyboard(.interactively)
    }

    private var inputBar: some View {
        HStack(spacing: 10) {
            TextField("Oder schreiben", text: $draft)
                .focused($typing)
                .submitLabel(.send)
                .onSubmit(send)
                .foregroundStyle(Theme.sand)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(Theme.plum, in: .capsule)
            if !draft.isEmpty {
                Button("Senden", systemImage: "arrow.up", action: send)
                    .labelStyle(.iconOnly)
                    .font(.headline)
                    .foregroundStyle(Theme.night)
                    .frame(width: 44, height: 44)
                    .background(Theme.ember, in: .circle)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
    }

    private func send() {
        assistant.send(draft)
        draft = ""
        typing = false
    }
}
