import AppKit
import CoreLocation

/// CoreWLAN needs Location authorisation to return real SSIDs, but it never
/// asks for it. Without an explicit CoreLocation request the app never appears
/// in Privacy & Security, and scans just come back empty.
@MainActor
final class LocationAuthorizer: NSObject, ObservableObject {
    @Published private(set) var status: CLAuthorizationStatus = .notDetermined

    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        status = manager.authorizationStatus
    }

    var isAuthorized: Bool {
        status == .authorized || status == .authorizedAlways
    }

    /// Only `.notDetermined` can produce a prompt. Once denied, the switch in
    /// System Settings is the only way back.
    var canPrompt: Bool {
        status == .notDetermined
    }

    func request() {
        manager.requestWhenInUseAuthorization()
    }

    func refresh() {
        status = manager.authorizationStatus
    }

    func openSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") else { return }
        NSWorkspace.shared.open(url)
    }

    var explanation: String {
        switch status {
        case .notDetermined:
            return "macOS needs Location access before it will reveal nearby network names."
        case .denied, .restricted:
            return "Location is denied, so scans return nothing. Turn on Wi-Fi Changer in System Settings › Privacy & Security › Location Services."
        default:
            return ""
        }
    }
}

extension LocationAuthorizer: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in self.refresh() }
    }
}
