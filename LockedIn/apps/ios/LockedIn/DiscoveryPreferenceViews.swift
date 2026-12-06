import CoreLocation
import LockedInKit
import SwiftUI

enum DiscoveryPreferencePage: Hashable {
    case matching, location, distance

    var title: String {
        switch self {
        case .matching: "Private matching"
        case .location: "Confirm your location"
        case .distance: "Distance preferences"
        }
    }
}

struct DiscoveryPreferenceScreen: View {
    let page: DiscoveryPreferencePage
    let client: DiscoveryPreferencesClient
    let location: DiscoveryProfileAccess.Location?
    let onFailure: (any Error) async -> Void
    let onSaved: () -> Void

    var body: some View {
        WorkspacePage {
            switch page {
            case .matching: NativeMatchingForm(client: client, onFailure: onFailure, onSaved: onSaved)
            case .location: NativeLocationForm(client: client, location: location, onFailure: onFailure, onSaved: onSaved)
            case .distance: NativeDistanceForm(client: client, onFailure: onFailure, onSaved: onSaved)
            }
        }
        .navigationTitle(page.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }
}

private func preferenceMessage(_ error: any Error) -> String {
    if let issue = error as? DiscoveryPreferenceError { return issue.copy }
    if let issue = error as? LockedInError { return issue.copy }
    return "Couldn’t complete that request. Please try again."
}

private struct NativeMatchingForm: View {
    let client: DiscoveryPreferencesClient
    let onFailure: (any Error) async -> Void
    let onSaved: () -> Void
    @State private var initial: DiscoveryMatchPreferences?
    @State private var canEdit = false
    @State private var birthday = Date()
    @State private var birthdaySet = false
    @State private var gender: DiscoveryMatchGender?
    @State private var all = false
    @State private var meet: Set<DiscoveryMatchGender> = []
    @State private var ageChoice: Bool?
    @State private var minimum = 18
    @State private var maximum = 120
    @State private var approvesBirthday = false
    @State private var asksRemoval = false
    @State private var issue: String?
    @State private var action: Task<Void, Never>?

    private var formatter: DateFormatter {
        let value = DateFormatter()
        value.locale = Locale(identifier: "en_US_POSIX")
        value.calendar = Calendar(identifier: .gregorian)
        value.timeZone = .current
        value.dateFormat = "yyyy-MM-dd"
        return value
    }
    private var birthdayString: String { formatter.string(from: birthday) }
    private var adult: Bool {
        guard let cutoff = Calendar(identifier: .gregorian).date(byAdding: .year, value: -18, to: Date()) else { return false }
        return birthdayString <= formatter.string(from: cutoff)
    }
    private var confirmsBirthday: Bool {
        if let saved = initial?.settings { return saved.birthDate != birthdayString }
        return initial?.requiresBirthDateConfirmation == true
    }
    private var ready: Bool {
        birthdaySet && adult && gender != nil && (all || !meet.isEmpty) &&
        (ageChoice == false || (ageChoice == true && minimum <= maximum)) &&
        (!confirmsBirthday || approvesBirthday)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Set up private matching").font(.system(.title2, design: .serif))
            if let initial {
                if canEdit {
                    Text("You’ll only see people who fit your preferences and whose preferences you fit. Your birthday and choices won’t appear on your profile.")
                        .foregroundStyle(LockedInTheme.muted)
                    fields
                    Button(initial.settings == nil ? "Save and continue" : "Save preferences") { save() }
                        .buttonStyle(LockedInPrimary()).disabled(!ready || action != nil)
                } else {
                    Text(initial.settings == nil ? "Matching setup is unavailable right now."
                         : "New matching settings are unavailable. You can still remove what you saved.")
                        .foregroundStyle(LockedInTheme.muted)
                }
                if initial.settings != nil {
                    Button("Remove matching preferences", role: .destructive) { asksRemoval = true }
                        .disabled(action != nil)
                }
            } else if issue == nil {
                ProgressView("Loading preferences…")
            }
            if let issue {
                Text(issue).foregroundStyle(LockedInTheme.accent)
                if initial == nil || issue == DiscoveryPreferenceError.matchingChanged.copy ||
                    issue == DiscoveryPreferenceError.birthdayConfirmation.copy {
                    Button("Reload saved preferences") { run { await load() } }
                }
            }
        }
        .lockedInCard()
        .task { await load() }
        .onDisappear { action?.cancel() }
        .confirmationDialog("Remove your private matching preferences?", isPresented: $asksRemoval, titleVisibility: .visible) {
            Button("Remove preferences", role: .destructive) {
                run { await submit { try await client.removeMatching() } }
            }
        } message: {
            Text("Your birthday and matching choices will be deleted. When matching is required, you’ll stop appearing in Discover until you set it up again. Existing chats and direct invites still work.")
        }
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 14) {
            if birthdaySet {
                DatePicker("Date of birth", selection: $birthday, in: ...Date(), displayedComponents: .date)
                    .onChange(of: birthday) { approvesBirthday = false }
                if !adult { Text("Discover is for adults 18 and older.").foregroundStyle(LockedInTheme.muted) }
            } else {
                Button("Choose date of birth") {
                    birthdaySet = true
                }
                .frame(minHeight: 44)
            }
            Picker("How you identify for matching", selection: $gender) {
                Text("Select one").tag(nil as DiscoveryMatchGender?)
                ForEach(DiscoveryMatchGender.allCases, id: \.self) { option in
                    Text(option.label).tag(Optional(option))
                }
            }
            Text("Who you’re open to meeting").font(.headline)
            Toggle("Open to all genders", isOn: $all)
            if !all {
                ForEach(DiscoveryMatchGender.allCases, id: \.self) { option in
                    Toggle(option.label, isOn: Binding(get: { meet.contains(option) }, set: {
                        if $0 { meet.insert(option) } else { meet.remove(option) }
                    }))
                }
            }
            Picker("Age preference", selection: $ageChoice) {
                Text("Select one").tag(nil as Bool?)
                Text("Any adult age").tag(Optional(false))
                Text("Choose an age range").tag(Optional(true))
            }
            if ageChoice == true {
                Picker("Youngest age", selection: $minimum) {
                    ForEach(18...120, id: \.self) { Text("\($0)").tag($0) }
                }
                Picker("Oldest age", selection: $maximum) {
                    ForEach(18...120, id: \.self) { Text("\($0)").tag($0) }
                }
                if minimum > maximum {
                    Text("The youngest age can’t be higher than the oldest.").foregroundStyle(LockedInTheme.accent)
                }
            }
            if confirmsBirthday {
                Toggle("I confirm this is my date of birth", isOn: $approvesBirthday)
            }
        }.disabled(action != nil)
    }

    private func run(_ operation: @escaping @MainActor () async -> Void) {
        guard action == nil else { return }
        action = Task { await operation(); action = nil }
    }

    private func load() async {
        issue = nil
        do {
            async let matching = client.matching()
            async let access = client.access()
            let (response, permissions) = try await (matching, access)
            guard !Task.isCancelled else { return }
            initial = response
            canEdit = response.required && permissions.canDiscover
            guard let settings = response.settings else {
                birthdaySet = false; birthday = Date(); approvesBirthday = false
                gender = nil; all = false; meet = []; ageChoice = nil; minimum = 18; maximum = 120
                return
            }
            birthdaySet = formatter.date(from: settings.birthDate) != nil
            if let date = formatter.date(from: settings.birthDate) { birthday = date }
            approvesBirthday = false
            gender = settings.gender
            switch settings.meetGenders {
            case .all: all = true; meet = []
            case .selected(let options): all = false; meet = Set(options)
            }
            ageChoice = settings.maxAge != nil
            minimum = settings.minAge
            maximum = settings.maxAge ?? 120
        } catch { if !Task.isCancelled { issue = preferenceMessage(error); await onFailure(error) } }
    }

    private func save() {
        guard ready, let gender else { return }
        let update = DiscoveryMatchingUpdate(revision: initial?.settings?.revision, birthDate: birthdayString,
            gender: gender, meet: DiscoveryMatchGender.allCases.filter { meet.contains($0) }, all: all,
            minAge: ageChoice == true ? minimum : 18, maxAge: ageChoice == true ? maximum : nil,
            confirmsBirthday: confirmsBirthday && approvesBirthday)
        run { await submit { try await client.saveMatching(update) } }
    }

    private func submit(_ operation: () async throws -> DiscoveryMatchPreferences) async {
        issue = nil
        do {
            _ = try await operation()
            if !Task.isCancelled { onSaved() }
        } catch { if !Task.isCancelled { issue = preferenceMessage(error); await onFailure(error) } }
    }
}

private struct NativeDistanceForm: View {
    let client: DiscoveryPreferencesClient
    let onFailure: (any Error) async -> Void
    let onSaved: () -> Void
    @State private var settings: DiscoveryDistanceSettings?
    @State private var query = ""
    @State private var locations: [DiscoverySearchLocation] = []
    @State private var token: String?
    @State private var found = false
    @State private var needsNewLocation = false
    @State private var miles = 25
    @State private var issue: String?
    @State private var action: Task<Void, Never>?

    private var searchText: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let settings {
                if let saved = settings.preference {
                    Text("Saved search location: \(saved.areaLabel ?? "Approximate area")")
                }
                if settings.configured {
                    Text("Search location").font(.headline)
                    TextField("City, neighborhood, or postal code", text: $query)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: query) { token = nil; locations = []; found = false; issue = nil }
                    Text("A home address isn’t required. Geoapify looks up what you enter. LockedIn saves only an approximate location and a broad place name when available.")
                        .foregroundStyle(LockedInTheme.muted)
                    Button("Find location") { search() }.disabled(!(3...160).contains(searchText.count))
                    if found && locations.isEmpty { Text("No locations found. Try adding a city or country.") }
                    if !locations.isEmpty {
                        Picker("Choose a search location", selection: $token) {
                            Text("Select one").tag(nil as String?)
                            ForEach(locations, id: \.token) { location in Text(location.label).tag(Optional(location.token)) }
                        }
                    }
                } else { Text("New location lookups are unavailable right now.") }
                if settings.configured || settings.preference != nil {
                    HStack {
                        Link("Geoapify", destination: URL(string: "https://www.geoapify.com/")!)
                        Link("© OpenStreetMap", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
                        Link("Other sources", destination: URL(string: "https://www.geoapify.com/products-and-services/")!)
                    }.font(.footnote)
                }
                Picker("Maximum distance", selection: $miles) {
                    ForEach([5, 10, 25, 50], id: \.self) { Text("\($0) mi").tag($0) }
                }.pickerStyle(.segmented)
                Text("You’ll only see each other if you’re within both people’s ranges. Distance is measured in a straight line.")
                    .foregroundStyle(LockedInTheme.muted)
                Button("Save preferences") {
                    run { _ = try await client.saveDistance(miles: miles, token: token); try Task.checkCancellation(); onSaved() }
                }
                .buttonStyle(LockedInPrimary())
                .disabled(token == nil && (settings.preference == nil || !searchText.isEmpty || needsNewLocation))
                if settings.preference != nil {
                    Button("Remove search location and browse by city", role: .destructive) {
                        run { _ = try await client.removeDistance(); try Task.checkCancellation(); onSaved() }
                    }
                }
            } else if issue == nil { ProgressView("Loading distance preferences…") }
            if let issue {
                Text(issue).foregroundStyle(LockedInTheme.accent)
                if settings == nil { Button("Retry") { run { try await load() } } }
            }
        }
        .disabled(action != nil)
        .lockedInCard()
        .task {
            do { try await load() } catch { if !Task.isCancelled { issue = preferenceMessage(error); await onFailure(error) } }
        }
        .onDisappear { action?.cancel() }
    }

    private func search() {
        let term = searchText
        run {
            token = nil
            locations = []
            found = false
            let matches = try await client.searchLocations(term)
            try Task.checkCancellation()
            locations = matches
            found = true
        }
    }

    private func load() async throws {
        let response = try await client.distance()
        try Task.checkCancellation()
        settings = response
        miles = response.preference?.maxDistanceMiles ?? 25
    }

    private func run(_ operation: @escaping @MainActor () async throws -> Void) {
        guard action == nil else { return }
        issue = nil
        action = Task {
            defer { action = nil }
            do { try await operation() } catch {
                guard !Task.isCancelled else { return }
                if error as? DiscoveryPreferenceError == .invalidLocationToken {
                    token = nil; locations = []; found = false; needsNewLocation = true
                }
                issue = preferenceMessage(error)
                await onFailure(error)
            }
        }
    }
}

private struct NativeLocationForm: View {
    let client: DiscoveryPreferencesClient
    let location: DiscoveryProfileAccess.Location?
    let onFailure: (any Error) async -> Void
    let onSaved: () -> Void
    @State private var locator = DiscoverOneShotLocation()
    @State private var lastCheck: DiscoveryProfileAccess.Location?
    @State private var action: Task<Void, Never>?
    @State private var issue: String?

    private var expiration: Date? {
        guard let raw = (lastCheck ?? location)?.expiresAt else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions.insert(.withFractionalSeconds)
        return formatter.date(from: raw) ?? ISO8601DateFormatter().date(from: raw)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Confirm your current area").font(.system(.title2, design: .serif))
            Text("LockedIn uses a one-time location check for local Discover. Other people don’t see your precise location.")
                .foregroundStyle(LockedInTheme.muted)
            if let expiration, expiration > Date() {
                Text("Current check active until \(expiration.formatted(date: .abbreviated, time: .shortened)).")
            }
            Button(action != nil ? "Checking location…" : expiration.map { $0 > Date() } == true ? "Update my location" : "Confirm my location") {
                issue = nil
                action = Task {
                    defer { action = nil }
                    do {
                        let fix = try await locator.read()
                        try Task.checkCancellation()
                        let confirmed = try await client.confirmLocation(latitude: fix.coordinate.latitude,
                            longitude: fix.coordinate.longitude, accuracy: fix.horizontalAccuracy)
                        try Task.checkCancellation()
                        lastCheck = confirmed
                        if confirmed.expiresAt == nil {
                            issue = "You’re outside an area where Discover is open right now."
                        } else {
                            onSaved()
                        }
                    } catch let error as DiscoverOneShotLocation.Failure {
                        if !Task.isCancelled { issue = error.copy }
                    } catch { if !Task.isCancelled { issue = preferenceMessage(error); await onFailure(error) } }
                }
            }
            .buttonStyle(LockedInPrimary()).disabled(action != nil)
            if let issue { Text(issue).foregroundStyle(LockedInTheme.accent) }
        }.lockedInCard()
        .onDisappear { action?.cancel(); locator.cancel() }
    }
}

@MainActor private final class DiscoverOneShotLocation: NSObject, @preconcurrency CLLocationManagerDelegate {
    enum Failure: Error {
        case denied, unavailable
        var copy: String {
            switch self {
            case .denied: "Location permission is off. Enable it for LockedIn in Settings to confirm your area."
            case .unavailable: "Couldn’t get your current location. Try again where your iPhone has a clearer signal."
            }
        }
    }
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation, any Error>?
    private var timeout: Task<Void, Never>?
    private var requested = false

    func read() async throws -> CLLocation {
        try Task.checkCancellation()
        return try await withCheckedThrowingContinuation { next in
            continuation = next
            requested = false
            manager.desiredAccuracy = kCLLocationAccuracyKilometer
            manager.delegate = self
            if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
            else { checkAuthorization() }
        }
    }

    func cancel() { finish(.failure(CancellationError())) }

    private func checkAuthorization() {
        guard continuation != nil else { return }
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            guard !requested else { return }
            requested = true
            manager.requestLocation()
            timeout = Task {
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
                finish(.failure(Failure.unavailable))
            }
        case .restricted, .denied: finish(.failure(Failure.denied))
        case .notDetermined: break
        @unknown default: finish(.failure(Failure.unavailable))
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { checkAuthorization() }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let fix = locations.last, abs(fix.timestamp.timeIntervalSinceNow) <= 30 else {
            finish(.failure(Failure.unavailable)); return
        }
        finish(.success(fix))
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        finish(.failure(Failure.unavailable))
    }

    private func finish(_ result: Result<CLLocation, any Error>) {
        guard let pending = continuation else { return }
        continuation = nil
        manager.delegate = nil
        manager.stopUpdatingLocation()
        timeout?.cancel()
        timeout = nil
        pending.resume(with: result)
    }
}
