import SwiftUI
import AppKit

// Palette: night sky over the Monastir coast
extension Color {
    static let nightIndigo = Color(red: 0.13, green: 0.14, blue: 0.36)
    static let seaTeal     = Color(red: 0.05, green: 0.47, blue: 0.52)
    static let lanternGold = Color(red: 0.93, green: 0.76, blue: 0.40)
}

struct ContentView: View {
    @EnvironmentObject var store: PrayerStore

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header

            if store.showLocationPanel {
                LocationPanel()
            }

            if let next = store.nextPrayer {
                NextPrayerCard(prayer: next,
                               countdown: store.countdownText,
                               progress: store.progress,
                               isTomorrow: store.nextIsTomorrow)
            } else if store.isLoading {
                ProgressView().frame(maxWidth: .infinity, minHeight: 140)
            } else {
                errorView
            }

            if !store.today.isEmpty {
                VStack(spacing: 2) {
                    ForEach(store.today) { prayer in
                        PrayerRow(prayer: prayer, state: store.state(of: prayer))
                    }
                }
            }

            if let error = store.errorMessage, store.nextPrayer != nil {
                Text(error).font(.system(size: 11)).foregroundStyle(.orange)
            }

            Divider()
            footer
        }
        .padding(16)
        .frame(width: 330)
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Button {
                    store.showLocationPanel.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: store.locationMode == .automatic ? "location.fill" : "mappin.and.ellipse")
                        Text(store.location.name).lineLimit(1)
                        Image(systemName: store.showLocationPanel ? "chevron.up" : "chevron.down")
                            .font(.system(size: 8, weight: .bold))
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Change location")
                Text(store.gregorianText)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                if !store.hijriText.isEmpty {
                    Text(store.hijriText)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button {
                Task { await store.refresh() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .rotationEffect(.degrees(store.isLoading ? 360 : 0))
                    .animation(store.isLoading ? .linear(duration: 0.8).repeatForever(autoreverses: false) : .default,
                               value: store.isLoading)
            }
            .buttonStyle(.borderless)
            .help("Refresh prayer times")
        }
    }

    private var errorView: some View {
        VStack(spacing: 8) {
            Image(systemName: "wifi.exclamationmark").font(.system(size: 24))
            Text(store.errorMessage ?? "No prayer times loaded yet.")
                .font(.system(size: 12))
                .multilineTextAlignment(.center)
            Button("Try again") { Task { await store.refresh() } }
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, minHeight: 140)
    }

    private var notificationSettings: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Toggle("Notifications", isOn: $store.notificationsEnabled)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11))
                Spacer()
                Picker("", selection: $store.reminderMinutes) {
                    ForEach(PrayerStore.reminderChoices, id: \.self) { m in
                        Text(m == 0 ? "At prayer time" : "Also \(m) min before").tag(m)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 150)
                .disabled(!store.notificationsEnabled)
            }

            if store.notificationsDenied {
                HStack(spacing: 6) {
                    Image(systemName: "bell.slash.fill")
                    Text("Notifications are blocked for Prayer Times.")
                    Spacer()
                    Button("Open Settings") { store.openNotificationSettings() }
                        .buttonStyle(.borderless)
                }
                .font(.system(size: 11))
                .foregroundStyle(.orange)
            } else if store.notificationsEnabled {
                HStack {
                    Text("Tap a bell above to mute that prayer.")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Send test") { store.sendTestNotification() }
                        .buttonStyle(.borderless)
                }
                .font(.system(size: 11))
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            notificationSettings
            HStack {
                Toggle("Open at login", isOn: $store.launchAtLogin)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11))
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .buttonStyle(.borderless)
                    .font(.system(size: 11))
                    .keyboardShortcut("q")
            }
            Text("Times from Aladhan API, \(store.location.methodLabel)")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
        }
    }
}

// MARK: - Location panel (automatic or chosen city)

struct LocationPanel: View {
    @EnvironmentObject var store: PrayerStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("", selection: $store.locationMode) {
                Text("Automatic").tag(LocationMode.automatic)
                Text("Choose city").tag(LocationMode.manual)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if store.locationMode == .automatic {
                automatic
            } else {
                citySearch
            }

            if let message = store.locationMessage {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
    }

    @ViewBuilder private var automatic: some View {
        if store.locationDenied {
            VStack(alignment: .leading, spacing: 6) {
                Label("Location access is off, showing \(store.location.name).", systemImage: "location.slash")
                    .foregroundStyle(.orange)
                Button("Open Location Settings") { store.openLocationSettings() }
                    .buttonStyle(.borderless)
            }
            .font(.system(size: 11))
        } else if store.isLocating {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Finding your location…")
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
        } else {
            HStack {
                Text("Follows your Mac’s location, checked every hour.")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Update now") { store.updateAutomaticLocation() }
                    .buttonStyle(.borderless)
            }
            .font(.system(size: 11))
        }
    }

    private var citySearch: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                TextField("Search a city, e.g. Sousse", text: $store.citySearch)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { store.searchCity() }
                Button {
                    store.searchCity()
                } label: {
                    if store.isSearching {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "magnifyingglass")
                    }
                }
                .buttonStyle(.borderless)
                .disabled(store.citySearch.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            ForEach(store.searchResults) { place in
                Button {
                    store.choose(place)
                } label: {
                    HStack {
                        Image(systemName: "mappin.circle.fill").foregroundStyle(Color.seaTeal)
                        Text(place.name).lineLimit(1)
                        Spacer()
                        Text(place.timeZone.abbreviation() ?? "")
                            .foregroundStyle(.secondary)
                    }
                    .font(.system(size: 12))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
            }
        }
    }
}

// MARK: - Glass card for the next prayer

struct NextPrayerCard: View {
    let prayer: Prayer
    let countdown: String
    let progress: Double
    let isTomorrow: Bool

    @EnvironmentObject var store: PrayerStore
    private var hovering: Bool { store.hoveredID == "card" }
    private var shine: Bool { store.shine }
    private let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(isTomorrow ? "Next prayer, tomorrow" : "Next prayer")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                Spacer()
                Image(systemName: prayer.symbol)
                    .font(.system(size: 18))
                    .foregroundStyle(Color.lanternGold)
                    .scaleEffect(hovering ? 1.15 : 1)
            }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(prayer.name)
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                Text(prayer.arabic)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.white.opacity(0.8))
                Spacer()
                Text(Fmt.time.string(from: prayer.time))
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }

            HStack(alignment: .lastTextBaseline, spacing: 6) {
                Text(countdown)
                    .font(.system(size: 36, weight: .light, design: .rounded))
                    .monospacedDigit()
                Text("left")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.7))
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.15))
                    Capsule()
                        .fill(LinearGradient(colors: [Color.lanternGold.opacity(0.7), Color.lanternGold],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(6, geo.size.width * progress))
                }
            }
            .frame(height: 5)
        }
        .foregroundStyle(.white)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                shape.fill(LinearGradient(colors: [.nightIndigo, .seaTeal],
                                          startPoint: .topLeading, endPoint: .bottomTrailing))
                shape.fill(.ultraThinMaterial)
                    .opacity(hovering ? 0.35 : 0.6)
                // Light sweep across the glass while hovered
                LinearGradient(colors: [.clear, .white.opacity(0.28), .clear],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(width: 110)
                    .rotationEffect(.degrees(18))
                    .offset(x: shine ? 280 : -280)
                    .opacity(hovering ? 1 : 0)
                // Top highlight that makes it read as glass
                LinearGradient(colors: [.white.opacity(hovering ? 0.22 : 0.12), .clear],
                               startPoint: .top, endPoint: .center)
            }
            .clipShape(shape)
        }
        .overlay(
            shape.strokeBorder(
                LinearGradient(colors: [.white.opacity(hovering ? 0.75 : 0.35), .white.opacity(0.05)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: 1)
        )
        .shadow(color: Color.seaTeal.opacity(hovering ? 0.55 : 0.2),
                radius: hovering ? 20 : 8, y: hovering ? 10 : 4)
        .scaleEffect(hovering ? 1.03 : 1)
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: hovering)
        .environment(\.colorScheme, .dark)
        .onHover { inside in
            if inside { store.hoveredID = "card" }
            else if store.hoveredID == "card" { store.hoveredID = nil }
        }
        .onAppear {
            store.shine = false
            DispatchQueue.main.async {
                withAnimation(.linear(duration: 2.4).repeatForever(autoreverses: false)) {
                    store.shine = true
                }
            }
        }
    }
}

// MARK: - Row for each time of the day

struct PrayerRow: View {
    let prayer: Prayer
    let state: RowState
    @EnvironmentObject var store: PrayerStore
    private var hovering: Bool { store.hoveredID == prayer.id }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: prayer.symbol)
                .frame(width: 22)
                .foregroundStyle(state == .next ? Color.seaTeal : .secondary)

            VStack(alignment: .leading, spacing: 1) {
                Text(prayer.name)
                    .font(.system(size: 13, weight: state == .next ? .semibold : .regular))
                Text(prayer.arabic)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if store.notificationsEnabled {
                Button {
                    store.toggleMute(prayer)
                } label: {
                    Image(systemName: store.isMuted(prayer) ? "bell.slash" : "bell.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(store.isMuted(prayer) ? Color.secondary : Color.lanternGold)
                        .frame(width: 18)
                }
                .buttonStyle(.borderless)
                .help(store.isMuted(prayer) ? "Turn on notification for \(prayer.name)"
                                            : "Mute notification for \(prayer.name)")
            }

            switch state {
            case .past:
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.secondary)
                    .font(.system(size: 11))
            case .next:
                Text("Next")
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Capsule().fill(Color.seaTeal.opacity(0.25)))
            case .upcoming:
                EmptyView()
            }

            Text(Fmt.time.string(from: prayer.time))
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .monospacedDigit()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(state == .next ? Color.seaTeal.opacity(0.14)
                      : (hovering ? Color.primary.opacity(0.06) : .clear))
        )
        .opacity(state == .past ? 0.5 : (prayer.isPrayer ? 1 : 0.8))
        .onHover { inside in
            if inside { store.hoveredID = prayer.id }
            else if store.hoveredID == prayer.id { store.hoveredID = nil }
        }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}
