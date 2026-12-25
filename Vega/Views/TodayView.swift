import SwiftUI

struct TodayView: View {
    @Environment(Assistant.self) private var assistant
    @State private var events: [EventItem] = []
    @State private var reminders: [ReminderItem] = []
    @State private var weatherProblem: String?
    @State private var eventProblem: String?
    @State private var reminderProblem: String?
    @State private var loading = true

    var body: some View {
        NavigationStack {
            List {
                Section { weather }.listRowBackground(Theme.plum)
                Section("Termine") {
                    if let eventProblem { note(eventProblem) }
                    else if events.isEmpty { note(loading ? "Wird geladen" : "Heute steht nichts an.") }
                    ForEach(events) { event in
                        HStack(alignment: .firstTextBaseline) {
                            Text(event.allDay ? "Ganztägig" : event.start.formatted(date: .omitted, time: .shortened))
                                .foregroundStyle(Theme.dust).monospacedDigit().frame(width: 88, alignment: .leading)
                            Text(event.title)
                        }
                    }
                }.listRowBackground(Theme.plum)
                Section("Erinnerungen") {
                    if let reminderProblem { note(reminderProblem) }
                    else if reminders.isEmpty { note(loading ? "Wird geladen" : "Alles erledigt.") }
                    ForEach(reminders.prefix(20)) { item in
                        HStack {
                            Button("\(item.title) erledigen", systemImage: "circle") { complete(item) }
                                .labelStyle(.iconOnly).buttonStyle(.borderless)
                            VStack(alignment: .leading) {
                                Text(item.title)
                                if let due = item.due {
                                    Text(DateWords.dayName(due)).font(.footnote)
                                        .foregroundStyle(due < Calendar.current.startOfDay(for: Date()) ? Theme.ember : Theme.dust)
                                }
                            }
                        }
                    }
                }.listRowBackground(Theme.plum)
            }
            .nightList()
            .navigationTitle(DateWords.format(Date(), "EEEE, d. MMMM"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if assistant.phase == .speaking {
                    Button("Stopp", systemImage: "stop.fill") { assistant.stop() }
                } else {
                    Button("Vorlesen", systemImage: "speaker.wave.2") { assistant.send("Briefing") }
                        .disabled(assistant.phase != .idle)
                }
            }
            .task { await load() }
            .refreshable { await load() }
        }
    }

    private func note(_ text: String) -> some View { Text(text).foregroundStyle(Theme.dust) }

    @ViewBuilder private var weather: some View {
        let service = assistant.hub.weather
        if let f = service.latest {
            let now = WeatherText.describe(f.current.code)
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(Int(f.current.temperature.rounded()))°").font(.system(size: 64, weight: .light, design: .serif))
                        Text("\(service.latestPlace), \(now.text)")
                        Text("Gefühlt \(Int(f.current.feelsLike.rounded()))°, Wind \(Int(f.current.wind.rounded())) km/h")
                            .font(.footnote).foregroundStyle(Theme.dust)
                    }
                    Spacer()
                    Image(systemName: now.symbol).font(.system(size: 44)).foregroundStyle(Theme.ember).accessibilityHidden(true)
                }
                HStack {
                    ForEach(Array(f.daily.time.indices), id: \.self) { i in day(f, i) }
                }
            }
            .padding(.vertical, 6)
        } else {
            note(weatherProblem ?? "Wetter wird geladen")
        }
    }

    private func day(_ f: Forecast, _ i: Int) -> some View {
        let date = Calendar.current.date(byAdding: .day, value: i, to: Date()) ?? Date()
        let state = WeatherText.describe(f.daily.code[i] ?? -1)
        return VStack(spacing: 6) {
            Text(DateWords.format(date, "EEEEEE")).font(.footnote).foregroundStyle(Theme.dust)
            Image(systemName: state.symbol).frame(height: 22).accessibilityLabel(state.text)
            Text(f.daily.high[i].map { "\(Int($0.rounded()))°" } ?? "?").font(.footnote.weight(.semibold))
            Text(f.daily.low[i].map { "\(Int($0.rounded()))°" } ?? "?").font(.footnote).foregroundStyle(Theme.dust)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func load() async {
        loading = true
        do { _ = try await assistant.hub.weather.forecast(city: nil); weatherProblem = nil } catch { weatherProblem = error.localizedDescription }
        do { events = try await assistant.hub.calendar.events(day: 0); eventProblem = nil } catch { eventProblem = error.localizedDescription }
        do { reminders = try await assistant.hub.calendar.reminders(); reminderProblem = nil } catch { reminderProblem = error.localizedDescription }
        loading = false
    }

    private func complete(_ item: ReminderItem) {
        do {
            try assistant.hub.calendar.complete(item.id)
            withAnimation { reminders.removeAll { $0.id == item.id } }
        } catch { reminderProblem = "\(item.title) ließ sich nicht abhaken." }
    }
}
