import SwiftUI

@main
struct WiFiChangerApp: App {
    @StateObject private var manager = WiFiManager()
    @StateObject private var location = LocationAuthorizer()
    @StateObject private var deviceModel = DeviceModelAdvertiser()
    // Seeded from notes; the live name is already spoofed so it can't be read back.
    @StateObject private var profiles = ProfileStore(fallbackOriginalName: "Alina's Mac mini")

    var body: some Scene {
        Window("Wi-Fi Changer", id: "main") {
            ContentView()
                .environmentObject(manager)
                .environmentObject(location)
                .environmentObject(deviceModel)
                .environmentObject(profiles)
                .frame(minWidth: 720, minHeight: 520)
                .task {
                    manager.bootstrap()
                    if location.canPrompt { location.request() }
                    await manager.scan()
                }
                .onChange(of: location.status) {
                    // The first scan usually runs before the user answers the
                    // prompt, so redo it once the answer lands.
                    Task { await manager.scan() }
                }
        }
        .windowResizability(.contentMinSize)
    }
}
