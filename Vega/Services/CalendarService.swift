import EventKit
import Foundation

struct EventItem: Identifiable, Sendable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let allDay: Bool
}

struct ReminderItem: Identifiable, Sendable {
    let id: String
    let title: String
    let due: Date?
}

/// Apple Kalender und Erinnerungen.
@MainActor
final class CalendarService {
    private let store = EKEventStore()

    private func allowEvents() async throws {
        if EKEventStore.authorizationStatus(for: .event) == .fullAccess { return }
        guard (try? await store.requestFullAccessToEvents()) == true else {
            throw SpokenError("Ich habe keinen Zugriff auf deinen Kalender. Erlaube es in den iPhone-Einstellungen unter Apps.")
        }
    }

    private func allowReminders() async throws {
        if EKEventStore.authorizationStatus(for: .reminder) == .fullAccess { return }
        guard (try? await store.requestFullAccessToReminders()) == true else {
            throw SpokenError("Ich habe keinen Zugriff auf deine Erinnerungen. Erlaube es in den iPhone-Einstellungen unter Apps.")
        }
    }

    func events(day: Int) async throws -> [EventItem] {
        try await allowEvents()
        let cal = Calendar.current
        guard let start = cal.date(byAdding: .day, value: day, to: cal.startOfDay(for: Date())),
              let end = cal.date(byAdding: .day, value: 1, to: start) else { return [] }
        return store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil))
            .sorted { $0.startDate < $1.startDate }
            .map { EventItem(id: "\($0.eventIdentifier ?? "")-\($0.startDate.timeIntervalSince1970)", title: $0.title ?? "Ohne Titel",
                             start: $0.startDate, end: $0.endDate, allDay: $0.isAllDay) }
    }

    func addEvent(_ title: String, at date: Date, allDay: Bool) async throws {
        try await allowEvents()
        guard let calendar = store.defaultCalendarForNewEvents else { throw SpokenError("Auf diesem iPhone ist kein Kalender eingerichtet.") }
        let e = EKEvent(eventStore: store)
        e.title = title
        e.startDate = date
        e.endDate = allDay ? date : date.addingTimeInterval(3600)
        e.isAllDay = allDay
        e.calendar = calendar
        if !allDay { e.addAlarm(EKAlarm(relativeOffset: -1800)) }
        try store.save(e, span: .thisEvent, commit: true)
    }

    func reminders() async throws -> [ReminderItem] {
        try await allowReminders()
        return await Self.fetch(store)
    }

    private nonisolated static func fetch(_ store: EKEventStore) async -> [ReminderItem] {
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        let items: [ReminderItem] = await withCheckedContinuation { c in
            store.fetchReminders(matching: predicate) { found in
                c.resume(returning: (found ?? []).map { r in
                    ReminderItem(id: r.calendarItemIdentifier, title: r.title ?? "Ohne Titel",
                                 due: r.dueDateComponents.flatMap { Calendar.current.date(from: $0) })
                })
            }
        }
        return items.sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
    }

    func addReminder(_ title: String, at date: Date?, hasTime: Bool) async throws {
        try await allowReminders()
        guard let list = store.defaultCalendarForNewReminders() else { throw SpokenError("Auf diesem iPhone ist keine Erinnerungsliste eingerichtet.") }
        let r = EKReminder(eventStore: store)
        r.title = title
        r.calendar = list
        if let date {
            let parts: Set<Calendar.Component> = hasTime ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day]
            r.dueDateComponents = Calendar.current.dateComponents(parts, from: date)
            if hasTime { r.addAlarm(EKAlarm(absoluteDate: date)) }
        }
        try store.save(r, commit: true)
    }

    func complete(_ id: String) throws {
        guard let r = store.calendarItem(withIdentifier: id) as? EKReminder else { return }
        r.isCompleted = true
        try store.save(r, commit: true)
    }
}
