import LockedInKit
import SwiftUI
import WidgetKit

private enum Card: String, CaseIterable {
    case pet = "Pet at Home", date = "Next Date", days = "Days Together"
    var kind: String { "LockedIn.LittlePal.\(self)" }
}

private struct Entry: TimelineEntry {
    let date: Date
    let snapshot: LittlePalWidgetSnapshot?
}

private struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { .init(date: .now, snapshot: nil) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(.init(date: .now, snapshot: context.isPreview ? nil : LittlePalWidgetCache.read()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let now = Date.now
        guard let snapshot = LittlePalWidgetCache.read(), snapshot.isFresh(at: now) else {
            completion(.init(entries: [.init(date: now, snapshot: nil)], policy: .never))
            return
        }
        var local = Calendar(identifier: .gregorian)
        local.timeZone = .autoupdatingCurrent
        let dates = [local, LittlePalDayMath.relationshipCalendar].compactMap {
            $0.date(byAdding: .day, value: 1, to: $0.startOfDay(for: now))
        }.filter { $0 < snapshot.expiresAt }
        let entries = Array(Set(dates + [now])).sorted().map { Entry(date: $0, snapshot: snapshot) }
        completion(.init(entries: entries + [.init(date: snapshot.expiresAt, snapshot: nil)], policy: .never))
    }
}

private struct CardView: View {
    let card: Card
    let entry: Entry
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var fresh: LittlePalWidgetSnapshot? {
        guard let snapshot = entry.snapshot, snapshot.isFresh(at: entry.date) else { return nil }
        return snapshot
    }

    var body: some View {
        Group {
            if card == .date, let count = fresh?.daysUntilPlan(now: entry.date) {
                metric("NEXT DATE", count == 0 ? "Date day" : count == 1 ? "Tomorrow" : "\(count) days", "calendar")
            } else if card == .days, let count = fresh?.daysTogether(now: entry.date) {
                metric("DAYS TOGETHER", count == 1 ? "1 day" : "\(count) days", "heart")
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    Text("OUR LITTLE PAL").font(.caption2.bold()).tracking(1.5)
                    FoxRoomArtwork(hasFox: true)
                        .accessibilityHidden(true)
                        .id(fresh?.hasFox == true)
                        .transition(.scale(scale: 0.97).combined(with: .opacity))
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.7), value: fresh?.hasFox == true)
                }
                .accessibilityLabel("Our Little Pal, fox at home")
            }
        }
        .widgetURL(LittlePalWidgetLink.url)
        .containerBackground(for: .widget) { Color(red: 0.27, green: 0.17, blue: 0.23) }
        .foregroundStyle(.white)
    }

    private func metric(_ label: String, _ value: String, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(label, systemImage: icon).font(.caption.bold()).tracking(1)
            Text(value).font(.system(.largeTitle, design: .serif)).minimumScaleFactor(0.6)
                .contentTransition(.numericText())
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.5), value: value)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .privacySensitive()
    }
}

private struct LittlePalWidget: Widget {
    let card: Card
    init() { card = .pet }
    init(card: Card) { self.card = card }
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: card.kind, provider: Provider()) { CardView(card: card, entry: $0) }
            .configurationDisplayName(card.rawValue)
            .description("A little look at Together.")
            .supportedFamilies([.systemMedium])
    }
}

@main struct LittlePalWidgets: WidgetBundle {
    var body: some Widget {
        LittlePalWidget(card: .pet)
        LittlePalWidget(card: .date)
        LittlePalWidget(card: .days)
    }
}
