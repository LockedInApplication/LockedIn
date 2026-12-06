import LockedInKit
import SwiftUI
import UIKit

struct OurWeekView: View {
    let store: LockedInStore
    let relationshipID: UUID
    let visible: Bool
    let isTop: Bool

    private struct LoadKey: Equatable {
        let isOpen: Bool
        let accessID: UUID?
    }

    private var recap: OurWeekStore? { store.ourWeek }
    private var accessID: UUID? { recap?.accessID(in: relationshipID) }
    private var isOpen: Bool { visible && isTop }
    private var loadKey: LoadKey { .init(isOpen: isOpen, accessID: accessID) }

    var body: some View {
        WorkspacePage {
            let snapshot = visible && accessID != nil ? recap?.value : nil
            heading(snapshot)
            if let snapshot, let accessID, let recap {
                highlights(snapshot, accessID: accessID, recap: recap)
                    .id(accessID)
            } else if visible {
                if recap?.isLoading == true || store.isBusy || (accessID != nil && recap?.issue == nil) {
                    ProgressView("Opening your recap…")
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(issueCopy).foregroundStyle(LockedInTheme.muted)
                        Button("Try again") { Task { await refresh() } }
                            .frame(minHeight: 44, alignment: .leading)
                    }
                    .lockedInCard()
                }
            }
        }
        .navigationTitle("Our Week Together")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task(id: loadKey) {
            let key = loadKey
            guard key.isOpen, let accessID = key.accessID, let recap else { return }
            await recap.load(in: relationshipID, accessID: accessID)
            guard !store.isSample else { return }
            while !Task.isCancelled, loadKey == key {
                do { try await Task.sleep(for: .seconds(30)) }
                catch { return }
                guard loadKey == key else { return }
                if !recap.isLoading { await recap.load(in: relationshipID, accessID: accessID) }
            }
        }
        .refreshable { await refresh() }
    }

    private var issueCopy: String {
        switch recap?.issue ?? store.error {
        case .spaceUnavailable, nil:
            "This recap isn’t available in this space right now."
        case .connection:
            "Couldn’t reach LockedIn. Check your connection and try again."
        case .tooManyRequests:
            "Give it a moment, then try again."
        default:
            "Couldn’t open your recap. Try again in a moment."
        }
    }

    private func heading(_ snapshot: TogetherOurWeek?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "heart.text.clipboard").font(.title2)
                .foregroundStyle(LockedInTheme.accent).accessibilityHidden(true)
            Text("A LITTLE LOOK BACK")
                .font(.caption.weight(.semibold)).tracking(2).foregroundStyle(LockedInTheme.accent)
            Text("Our Week Together")
                .font(LockedInTheme.title())
                .accessibilityAddTraits(.isHeader)
            if let snapshot {
                Text(weekSpan(snapshot)).foregroundStyle(LockedInTheme.muted)
            }
            if visible, accessID != nil, let pair = store.overview?.relationship, pair.id == relationshipID {
                Label(store.isSample ? "Sample recap · Only on this device" : "Only you and \(pair.partner.name)",
                      systemImage: "lock")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(LockedInTheme.muted)
            }
        }
        .lockedInCard(surface: LockedInTheme.peach)
    }

    @ViewBuilder private func highlights(_ snapshot: TogetherOurWeek, accessID: UUID, recap: OurWeekStore) -> some View {
        if snapshot.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Room for more memories")
                    .font(LockedInTheme.title(23, relativeTo: .title2)).accessibilityAddTraits(.isHeader)
                Text("When you share a photo, finish a plan, or mark a conversation discussed, you can revisit it here.")
                    .foregroundStyle(LockedInTheme.muted)
            }
            .lockedInCard()
        }
        if !snapshot.plans.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                sectionTitle("Things we did")
                ForEach(snapshot.plans) { plan in
                    NavigationLink(value: TogetherRoute.plan(relationshipID: relationshipID, planID: plan.id)) {
                        OurWeekRow(title: plan.title, detail: "\(dayLabel(plan.completedAt)) · Marked done") {
                            icon("calendar.badge.checkmark")
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        if !snapshot.memories.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                sectionTitle("Moments we kept")
                ForEach(Array(snapshot.memories.enumerated()), id: \.element.id) { index, photo in
                    NavigationLink(value: TogetherRoute.memory(relationshipID: relationshipID, photoID: photo.id)) {
                        let detail = "\(dayLabel(photo.sharedAt)) · \(photo.envelopeTitle ?? "Shared photo")"
                        if index == 0 {
                            VStack(alignment: .leading, spacing: 10) {
                                OurWeekThumbnail(recap: recap, relationshipID: relationshipID, accessID: accessID,
                                                 photoID: photo.id, featured: true).accessibilityHidden(true)
                                Text(verbatim: photo.title).font(LockedInTheme.title(24, relativeTo: .title2))
                                Text(verbatim: detail).font(.footnote).foregroundStyle(LockedInTheme.muted)
                            }
                            .lockedInCard(surface: LockedInTheme.blush)
                            .accessibilityElement(children: .combine)
                        } else {
                            OurWeekRow(title: photo.title, detail: detail) {
                                OurWeekThumbnail(recap: recap, relationshipID: relationshipID, accessID: accessID, photoID: photo.id)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        if let topic = snapshot.topic {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "bubble.left.and.bubble.right")
                    .foregroundStyle(LockedInTheme.accent).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: topic.title).font(.headline)
                    Text("\(dayLabel(topic.discussedAt)) · Marked discussed in Room to Talk")
                        .font(.footnote).foregroundStyle(LockedInTheme.muted)
                }
            }
            .lockedInCard()
            .accessibilityElement(children: .combine)
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title).font(LockedInTheme.title(24, relativeTo: .title2)).accessibilityAddTraits(.isHeader)
    }

    private func icon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 19, weight: .medium))
            .foregroundStyle(LockedInTheme.accent)
            .frame(width: 48, height: 48)
            .background(LockedInTheme.blush, in: .rect(cornerRadius: 10))
    }

    private func refresh() async {
        guard isOpen, let recap else { return }
        if let accessID {
            await recap.load(in: relationshipID, accessID: accessID)
        } else {
            // The changed access ID restarts the scoped load after a fresh
            // overview and Lock In check.
            await store.refresh()
        }
    }
}

private struct OurWeekRow<Picture: View>: View {
    let title: String
    let detail: String
    @ViewBuilder let picture: Picture

    var body: some View {
        HStack(spacing: 11) {
            picture.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: title).font(.headline).foregroundStyle(LockedInTheme.ink)
                Text(verbatim: detail).font(.footnote).foregroundStyle(LockedInTheme.muted)
            }
            Spacer(minLength: 5)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                .foregroundStyle(LockedInTheme.accent).accessibilityHidden(true)
        }
        .padding(.horizontal, 11).padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
        .background(LockedInTheme.paper, in: .rect(cornerRadius: 13))
        .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(LockedInTheme.rule).allowsHitTesting(false) }
        .contentShape(.rect(cornerRadius: 13))
        .accessibilityElement(children: .combine)
    }
}

private struct OurWeekThumbnail: View {
    let recap: OurWeekStore
    let relationshipID: UUID
    let accessID: UUID
    let photoID: UUID
    var featured = false
    @State private var image: UIImage?

    var body: some View {
        Rectangle().fill(LockedInTheme.blush)
            .overlay {
                if let image, recap.accessID(in: relationshipID) == accessID {
                    GeometryReader { bounds in
                        Image(uiImage: image).resizable().scaledToFill()
                            .frame(width: bounds.size.width, height: bounds.size.height).clipped()
                    }
                } else {
                    Image(systemName: "photo").foregroundStyle(LockedInTheme.accent)
                }
            }
            .frame(width: featured ? nil : 48, height: featured ? 190 : 48)
            .clipShape(.rect(cornerRadius: featured ? 16 : 10))
            .task(id: accessID) {
                guard image == nil, let data = try? await recap.readThumbnail(photoID, in: relationshipID, accessID: accessID),
                      !Task.isCancelled else { return }
                image = UIImage(data: data)
            }
    }
}

private let recapTimeZone = TimeZone(secondsFromGMT: 0)!

private func weekSpan(_ recap: TogetherOurWeek) -> String {
    let formatter = DateIntervalFormatter()
    formatter.timeZone = recapTimeZone
    formatter.dateStyle = .medium
    formatter.timeStyle = .none
    return formatter.string(from: recap.startsOn, to: recap.endsOn)
}

private func dayLabel(_ date: Date) -> String {
    let style = Date.FormatStyle(date: .omitted, time: .omitted, timeZone: recapTimeZone)
    return date.formatted(style.weekday(.abbreviated).month(.abbreviated).day())
}
