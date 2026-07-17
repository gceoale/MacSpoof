import SwiftUI

@main
struct WiFiChangerApp: App {
    @StateObject private var manager = WiFiManager()
    @StateObject private var location = LocationAuthorizer()
    @StateObject private var deviceModel = DeviceModelAdvertiser()
    @StateObject private var profiles = ProfileStore()

    var body: some Scene {
        Window("MacSpoof", id: "main") {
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
