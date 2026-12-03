import SwiftUI

@main
struct PrayerTimesApp: App {
    @StateObject private var store = PrayerStore()

    var body: some Scene {
        MenuBarExtra {
            ContentView()
                .environmentObject(store)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "moon.stars.fill")
                Text(store.menuBarTitle)
                    .monospacedDigit()
            }
        }
        .menuBarExtraStyle(.window)
    }
}
