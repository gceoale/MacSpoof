import SwiftUI

@main
struct WiFiChangerApp: App {
    @StateObject private var manager = WiFiManager()

    var body: some Scene {
        Window("Wi-Fi Changer", id: "main") {
            ContentView()
                .environmentObject(manager)
                .frame(minWidth: 720, minHeight: 520)
                .task {
                    manager.bootstrap()
                    await manager.scan()
                }
        }
        .windowResizability(.contentMinSize)
    }
}
