import LockedInKit
import SwiftUI

struct LittlePalView: View {
    let store: LockedInStore
    let relationshipID: UUID
    let visible: Bool
    let opensSettings: Bool
    let onOpenNotes: (Bool) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var name = ""
    @State private var day = Date.now
    @State private var run: UUID?
    @State private var awake = false
    @State private var settings = false
    @AppStorage("littlePalWidgetConsent") private var widgetConsent = ""

    private var pal: LittlePalStore? { store.littlePal }
    private var ready: Bool { visible && pal?.accessibleRelationshipID == relationshipID }
    private var earliest: Date { TogetherPlan.parseCalendarDay(LittlePalDayMath.earliestDay) ?? .distantPast }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("OUR LITTLE PAL").font(.caption.weight(.bold)).tracking(3)
                    .foregroundStyle(LockedInTheme.accent)
                if ready, let pal, let space = pal.data {
                    Text(space.pet.map { "\($0.name)’s home" } ?? "A little home for two")
                        .font(.system(.largeTitle, design: .serif))
                        .accessibilityAddTraits(.isHeader)
                    room(space)
                    if space.pet != nil, !store.isSample {
                        LittlePalConnectFour(store: store, relationshipID: relationshipID) { awake = true }
                    }
                    if space.pet == nil, let version = space.adoptionVersion {
                        Text("Your fox moves in after you both agree.")
                        if let proposal = space.adoptionProposal {
                            Text(proposal.yours ? "Waiting for your partner to agree on \(proposal.name)." :
                                 "Your partner suggested \(proposal.name).")
                            if proposal.yours {
                                Button("Withdraw request") { save(.withdrawAdoption(version: proposal.version)) }
                                    .disabled(pal.isBusy)
                                if store.isSample {
                                    Button("Have Sam confirm adoption (sample)") {
                                        Task { await pal.confirmSampleAdoptionAsPartner(proposal.version, in: relationshipID) }
                                    }
                                    .disabled(pal.isBusy)
                                }
                            } else {
                                Button("Adopt \(proposal.name) together") { save(.confirmAdoption(version: proposal.version)) }
                                    .buttonStyle(LockedInPrimary()).disabled(pal.isBusy)
                            }
                        }
                        TextField("Name your fox", text: $name)
                            .textFieldStyle(.roundedBorder)
                        Button(space.adoptionProposal == nil ? "Suggest adopting a fox" : "Suggest a different name") {
                            guard let clean = LittlePalName.normalized(name) else { return }
                            save(.proposeAdoption(name: clean, version: version))
                        }
                        .buttonStyle(LockedInPrimary())
                        .disabled(pal.isBusy || LittlePalName.normalized(name) == nil)
                    } else if space.pet == nil { Text("Shared adoption isn’t available on this server yet.") }
                    Button { onOpenNotes(true) } label: {
                        Label("Leave a little note", systemImage: "envelope")
                    }
                    .buttonStyle(LockedInPrimary())
                    TimelineView(.everyMinute) { tick in
                        summaryCards(LittlePalRoomSummary(space: space, plans: store.plans ?? [], now: tick.date))
                    }
                } else if ready, pal?.issue == nil {
                    ProgressView("Opening your little room…")
                }
                if ready, let issue = pal?.issue {
                    Text(issue == .spaceUnavailable ? "Our Little Pal isn’t available here yet." : issue.copy)
                    Button("Try again") { Task { await pal?.load(in: relationshipID) } }
                        .disabled(pal?.isBusy == true)
                }
            }
            .padding(22)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background(LockedInTheme.canvas)
        .foregroundStyle(LockedInTheme.ink)
        .navigationTitle("Our Little Pal")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if opensSettings { settings = true } }
        .toolbar {
            if ready, pal?.data != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { settings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Little Pal settings")
                }
            }
        }
        .sheet(isPresented: $settings) {
            NavigationStack {
                if ready, let pal, let space = pal.data {
                    WorkspacePage {
                        dateControls(space, busy: pal.isBusy)
                        if let owner = store.overview?.user.id, LittlePalWidgetCache.url != nil {
                            let scope = LittlePalWidgetPublisher.scope(owner, relationshipID, sample: store.isSample)
                            Toggle(store.isSample ? "Show sample dates on Home Screen" : "Show Together dates on Home Screen",
                                   isOn: Binding(get: { widgetConsent == scope }, set: { widgetConsent = $0 ? scope : "" }))
                            Text("Optional, on this iPhone only. The widget can show date counts, never your pet’s name or plan titles.")
                                .font(.footnote).foregroundStyle(LockedInTheme.muted)
                        }
                        if let issue = pal.issue { Text(issue.copy).foregroundStyle(LockedInTheme.accent) }
                    }
                    .navigationTitle("Little Pal settings")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { settings = false } }
                    }
                }
            }
        }
        .task(id: ready) {
            guard ready else { return }
            await pal?.load(in: relationshipID)
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
                await pal?.load(in: relationshipID, quietly: true)
            }
        }
        .task(id: run) {
            guard let ticket = run, ready, pal?.data?.pet != nil else { return }
            let greeting = LittlePalGreeting(reduceMotion: reduceMotion)
            withAnimation(greeting == .animated ? .easeOut(duration: 0.45) : nil) { awake = true }
            do { try await Task.sleep(for: .milliseconds(1000)) } catch { return }
            withAnimation(greeting == .animated ? .easeInOut(duration: 0.5) : nil) { awake = false }
            if run == ticket { stopScene() }
        }
        .onChange(of: ready) { _, active in if !active { stopScene(); settings = false } }
        .onChange(of: pal?.data != nil) { _, available in if !available { settings = false; stopScene() } }
        .onChange(of: settings) { _, open in
            if open { stopScene() }
        }
        .onChange(of: reduceMotion) { _, reduced in if reduced { stopScene() } }
        .onDisappear { stopScene() }
    }

    private func room(_ space: LittlePalSpace) -> some View {
        ZStack(alignment: .topTrailing) {
            if let pet = space.pet {
                Button {
                    if ready, run == nil { run = UUID() }
                } label: {
                    denImage("CozyDenFox")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(pet.name) in the cozy den")
                .accessibilityHint("Tap to say hello")
                .accessibilityValue(awake ? "Says hello" : "Resting")
            } else {
                denImage("CozyDenEmpty").accessibilityElement(children: .ignore)
                    .accessibilityLabel("A cozy den waiting for your fox")
            }
            Button { onOpenNotes(false) } label: {
                Image(systemName: "envelope.fill")
                    .font(.title2)
                    .foregroundStyle(LockedInTheme.accent)
                    .frame(width: 48, height: 48)
                    .background(LockedInTheme.paper, in: .rect(cornerRadius: 12))
                    .rotationEffect(.degrees(-7))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open Together notes")
            .padding(16)
        }
    }

    private func denImage(_ name: String) -> some View {
        GeometryReader { box in
            ZStack(alignment: .bottomTrailing) {
                Image(name).resizable().scaledToFill()
                    .frame(width: box.size.width, height: box.size.height)
                if name == "CozyDenFox", !reduceMotion {
                    Image("CozyDenAwake").resizable().scaledToFill()
                        .frame(width: box.size.width, height: box.size.height)
                        .opacity(awake ? 1 : 0)
                }
                if awake {
                    Image(systemName: "heart.fill").foregroundStyle(.white)
                        .padding(16).transition(.scale.combined(with: .opacity))
                }
            }
            .accessibilityHidden(true)
        }
        .frame(height: 270)
        .clipShape(.rect(cornerRadius: 24))
        .contentShape(.rect)
    }

    private func summaryCards(_ summary: LittlePalRoomSummary) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 10) { dateCards(summary) }
                VStack(spacing: 10) { dateCards(summary) }
            }
            if summary.needsDateReview {
                Button("Review your partner’s start date") { settings = true }
                    .font(.footnote.weight(.semibold)).frame(minHeight: 44)
            }
        }
    }

    @ViewBuilder private func dateCards(_ summary: LittlePalRoomSummary) -> some View {
        keepsake("Next Date", icon: "calendar", value: summary.nextDate.map(formatted) ?? "Nothing planned")
        let count = summary.daysTogether.map { $0 == 1 ? "1 day" : "\($0.formatted()) days" }
        Button { settings = true } label: {
            keepsake("Days Together", icon: "heart", value: count ?? "Set a start date")
        }
        .buttonStyle(.plain)
    }

    private func keepsake(_ title: String, icon: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon).font(.footnote.weight(.semibold)).foregroundStyle(LockedInTheme.accent)
                .fixedSize(horizontal: true, vertical: false)
            Text(value).font(.system(.title3, design: .serif)).foregroundStyle(LockedInTheme.ink)
        }
        .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
        .padding(12)
        .background(LockedInTheme.paper, in: .rect(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }

    private func dateControls(_ space: LittlePalSpace, busy: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Days Together").font(.system(.title2, design: .serif))
            if let days = LittlePalDayMath.daysTogether(since: space.startDay) {
                Text(days == 1 ? "1 day together" : "\(days) days together")
            } else {
                Text("Pick a date that feels like your beginning. It only counts after you both agree.")
            }
            if let proposal = space.proposal {
                Text(proposal.yours ? "Waiting for your partner to confirm \(formatted(proposal.day))." :
                    "Your partner picked \(formatted(proposal.day)).")
                if proposal.yours {
                    Button("Withdraw date request") { save(.withdrawDay(version: proposal.version)) }
                }
                if !proposal.yours {
                    Button("Confirm \(formatted(proposal.day))") { save(.confirmDay(version: proposal.version)) }
                } else if store.isSample {
                    Button("Have Sam confirm (sample)") {
                        Task { await store.confirmSampleLittlePalDay(proposal.version, in: relationshipID) }
                    }
                }
            }
            DatePicker(space.startDay == nil ? "Your start date" : "Change start date",
                       selection: $day, in: earliest...Date.now, displayedComponents: .date)
                .environment(\.timeZone, .gmt)
            Button(space.startDay == nil && space.proposal == nil ? "Suggest this date" : "Send for approval") {
                save(.proposeDay(day: LittlePalDayMath.relationshipDay(for: day)))
            }
            .disabled(LittlePalDayMath.relationshipDay(for: day) == space.proposal?.day ||
                      LittlePalDayMath.relationshipDay(for: day) == space.startDay)
        }
        .disabled(busy)
    }

    private func formatted(_ day: String) -> String {
        guard let date = TogetherPlan.parseCalendarDay(day) else { return day }
        return date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: .gmt))
    }

    private func save(_ action: LittlePalAction) { Task { await pal?.save(action, in: relationshipID) } }
    private func stopScene() { run = nil; awake = false }
}

struct LittlePalConnectFour: View {
    let store: LockedInStore
    let relationshipID: UUID
    var startOpen = false
    let onFed: () -> Void
    @State private var game: LittlePalGame?
    @State private var open = false
    @State private var busy = false
    @State private var message = ""
    @State private var fed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let game, game.canPlay {
                let feedable = game.feedableTreats ?? (game.match?.isDraw == true ||
                    (game.match?.winner != nil && game.match?.winner == game.player) ? game.treats : 0)
                Text(open ? "Connect Four" : "Play Together").font(.title2.bold())
                if open {
                    Button("Back to the den") { open = false }
                    if let match = game.match {
                        if let winner = match.winner {
                            Text(winner == game.player ? "You won!" : "Your partner won!").font(.headline)
                        } else if match.isDraw {
                            Text("It’s a draw!").font(.headline)
                        } else {
                            Text(match.turn == game.player ? "Your turn" : "Waiting for your partner")
                        }
                        HStack(spacing: 3) {
                            ForEach(0..<7) { column in
                                Button {
                                    send(.drop, column: column)
                                } label: {
                                    VStack(spacing: 4) {
                                        ForEach(match.cells.indices, id: \.self) { row in
                                            let cell = match.cells[row].indices.contains(column) ? match.cells[row][column] : 0
                                            Circle().fill(cell == 1 ? Color.pink : cell == 2 ? Color.orange : LockedInTheme.paper)
                                                .overlay { if cell != 0 { Image(systemName: cell == 1 ? "circle" : "diamond").foregroundStyle(.black) } }
                                                .accessibilityHidden(true)
                                        }
                                    }
                                    .frame(maxWidth: .infinity)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Column \(column + 1)")
                                .disabled(busy || match.turn == nil || match.turn != game.player || match.cells.first?[safeGameColumn: column] != 0)
                            }
                        }
                        .padding(8).background(LockedInTheme.accent, in: .rect(cornerRadius: 12))
                    }
                    if game.match?.turn == nil {
                        Button(game.match == nil ? "Start a match" : "Play again") { send(.start) }
                            .buttonStyle(LockedInPrimary()).disabled(busy)
                    }
                } else {
                    Text("Finish a match to earn a fox treat.")
                    Button(game.match?.turn == nil ? "Play Connect Four" : "Open match") { open = true }
                        .buttonStyle(LockedInPrimary())
                }
                if game.treats > 0 || fed {
                    VStack(alignment: .leading, spacing: 12) {
                        Image(fed ? "CozyDenFed" : "CozyDenAwake").resizable().scaledToFit()
                            .accessibilityLabel(fed ? "Your fox stands smiling under a burst of confetti" : "Your fox awake in its cozy den")
                        Text(fed ? "Happy fox!" : "Hooray! A treat for your fox").font(.system(.title2, design: .serif).bold())
                        Text(fed ? "Your fox loved the treat you earned together." :
                             "You finished a match together. Time for a little snack!")
                        if feedable > 0 {
                            Button(feedable > 1 ? "Feed our fox (\(feedable))" : "Feed our fox") { send(.feed) }
                                .buttonStyle(LockedInPrimary()).disabled(busy)
                        } else if game.treats > 0 {
                            Text("Your partner earned a treat for your fox.")
                        }
                    }
                    .padding(14)
                    .background(LockedInTheme.blush, in: .rect(cornerRadius: 18))
                }
                if !message.isEmpty { Text(message).font(.footnote) }
            }
        }
        .onAppear { if startOpen { open = true } }
        .task(id: open) {
            while !Task.isCancelled {
                if let fresh = try? await store.littlePalGame(in: relationshipID), !Task.isCancelled { install(fresh) }
                do { try await Task.sleep(for: .seconds(open ? 3 : 12)) } catch { return }
            }
        }
    }

    private func install(_ next: LittlePalGame) {
        if next.revision >= (game?.revision ?? 0) { game = next }
    }

    private func send(_ action: LittlePalGameAction, column: Int? = nil) {
        guard let game, !busy else { return }
        busy = true
        message = ""
        if action != .feed { fed = false }
        Task {
            defer { busy = false }
            do {
                install(try await store.littlePalGame(in: relationshipID, action: action, revision: game.revision, column: column))
                if action == .feed { fed = true; onFed() }
            } catch {
                message = "The move wasn’t saved. Check the board and try again."
                if let fresh = try? await store.littlePalGame(in: relationshipID) { install(fresh) }
            }
        }
    }
}

private extension Array {
    subscript(safeGameColumn index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
