import CoreWLAN
import Foundation

struct ScannedNetwork: Identifiable, Hashable {
    let id: String
    let ssid: String
    let rssi: Int
    let channel: Int
    let security: String

    /// Rough bars, matching how macOS buckets signal strength.
    var bars: Int {
        switch rssi {
        case (-60)...: return 4
        case (-70)..<(-60): return 3
        case (-80)..<(-70): return 2
        default: return 1
        }
    }
}

@MainActor
final class WiFiManager: ObservableObject {
    @Published var networks: [ScannedNetwork] = []
    @Published var currentMAC: String = "—"
    @Published var permanentMAC: String = "—"
    @Published var interfaceName: String = "—"
    @Published var connectedSSID: String?

    @Published var desiredMAC: String = ""
    @Published var desiredDeviceName: String = ""

    @Published var isScanning = false
    @Published var isApplying = false
    @Published var status: String = ""
    @Published var isError = false

    private let client = CWWiFiClient.shared()

    private var interface: CWInterface? {
        client.interface(withName: interfaceName == "—" ? nil : interfaceName)
    }

    // MARK: - Lifecycle

    func bootstrap() {
        do {
            let name = try SystemIdentity.wifiInterface()
            interfaceName = name
            permanentMAC = try SystemIdentity.permanentMAC().description
            refreshCurrentState()
            desiredMAC = currentMAC
            desiredDeviceName = SystemIdentity.currentDeviceName()
        } catch {
            report(error)
        }
    }

    func refreshCurrentState() {
        guard interfaceName != "—" else { return }
        currentMAC = (try? SystemIdentity.currentMAC(interface: interfaceName))?.description ?? "—"
        connectedSSID = interface?.ssid()
    }

    var isSpoofed: Bool {
        currentMAC != "—" && currentMAC != permanentMAC
    }

    // MARK: - Scanning

    func scan() async {
        guard let interface else {
            report(IdentityError.noWiFiInterface)
            return
        }

        isScanning = true
        status = "Scanning…"
        isError = false
        defer { isScanning = false }

        let name = interfaceName
        let result: Result<[ScannedNetwork], Error> = await Task.detached {
            do {
                guard let iface = CWWiFiClient.shared().interface(withName: name) else {
                    throw IdentityError.noWiFiInterface
                }
                let found = try iface.scanForNetworks(withSSID: nil)
                let mapped = found.compactMap { network -> ScannedNetwork? in
                    guard let ssid = network.ssid, !ssid.isEmpty else { return nil }
                    return ScannedNetwork(
                        id: network.bssid ?? ssid,
                        ssid: ssid,
                        rssi: network.rssiValue,
                        channel: network.wlanChannel?.channelNumber ?? 0,
                        security: Self.describeSecurity(network)
                    )
                }
                return .success(mapped)
            } catch {
                return .failure(error)
            }
        }.value

        switch result {
        case .success(let found):
            // One SSID can appear once per band and per AP; keep the strongest.
            var strongest: [String: ScannedNetwork] = [:]
            for network in found {
                if let existing = strongest[network.ssid], existing.rssi >= network.rssi { continue }
                strongest[network.ssid] = network
            }
            networks = strongest.values.sorted { $0.rssi > $1.rssi }
            status = networks.isEmpty
                ? "No networks found. macOS requires Location Services for Wi-Fi scanning. Grant it in System Settings › Privacy & Security › Location Services."
                : "Found \(networks.count) network\(networks.count == 1 ? "" : "s")."
            isError = networks.isEmpty
        case .failure(let error):
            report(error)
        }

        _ = interface
    }

    nonisolated private static func describeSecurity(_ network: CWNetwork) -> String {
        if network.supportsSecurity(.none) { return "Open" }
        if network.supportsSecurity(.wpa3Personal) || network.supportsSecurity(.wpa3Transition) { return "WPA3" }
        if network.supportsSecurity(.wpa2Personal) { return "WPA2" }
        if network.supportsSecurity(.wpaPersonal) { return "WPA" }
        if network.supportsSecurity(.WEP) || network.supportsSecurity(.dynamicWEP) { return "WEP" }
        return "Secured"
    }

    // MARK: - Identity

    func randomizeKeepingVendor() {
        guard let permanent = MACAddress(permanentMAC) else { return }
        desiredMAC = MACAddress.random(keepingOUI: permanent.oui).description
    }

    func randomizeFully() {
        desiredMAC = MACAddress.randomLocallyAdministered().description
    }

    func randomize(vendor: (name: String, oui: [UInt8])) {
        desiredMAC = MACAddress.random(keepingOUI: vendor.oui).description
    }

    func restorePermanent() {
        desiredMAC = permanentMAC
    }

    /// Applies identity changes, then optionally joins `network`. The MAC can
    /// only be set while the interface is disassociated, so the ordering here is
    /// load-bearing: drop the link, change identity, then join.
    func apply(connectingTo network: ScannedNetwork?, password: String) async {
        guard !isApplying else { return }
        isApplying = true
        isError = false
        defer { isApplying = false }

        let macChanged = desiredMAC.lowercased() != currentMAC.lowercased()
        let nameChanged = desiredDeviceName != SystemIdentity.currentDeviceName()

        var newMAC: MACAddress?
        if macChanged {
            guard let parsed = MACAddress(desiredMAC) else {
                report(message: "\"\(desiredMAC)\" is not a valid unicast MAC address.")
                return
            }
            newMAC = parsed
        }

        do {
            if macChanged || network != nil {
                status = "Disconnecting…"
                interface?.disassociate()
                try await Task.sleep(nanoseconds: 500_000_000)
            }

            if let script = SystemIdentity.applyScript(
                interface: interfaceName,
                mac: newMAC,
                deviceName: nameChanged ? desiredDeviceName : nil
            ) {
                status = "Waiting for authorisation…"
                try Shell.runPrivileged(script)
            }

            if let newMAC {
                try await Task.sleep(nanoseconds: 300_000_000)
                let actual = try SystemIdentity.currentMAC(interface: interfaceName)
                guard actual == newMAC else {
                    refreshCurrentState()
                    throw IdentityError.macRejected(requested: newMAC, actual: actual)
                }
            }

            refreshCurrentState()

            if let network {
                status = "Joining \(network.ssid)…"
                try await join(network, password: password)
            }

            refreshCurrentState()
            status = summarise(joined: network, macChanged: macChanged, nameChanged: nameChanged)
            isError = false
        } catch {
            report(error)
        }
    }

    private func join(_ network: ScannedNetwork, password: String) async throws {
        guard let interface else { throw IdentityError.noWiFiInterface }

        let name = interfaceName
        let ssid = network.ssid
        let result: Result<Void, Error> = await Task.detached {
            do {
                guard let iface = CWWiFiClient.shared().interface(withName: name) else {
                    throw IdentityError.noWiFiInterface
                }
                // Re-scan for the live CWNetwork: associate() needs the actual
                // object from a scan, not one reconstructed from our struct.
                let found = try iface.scanForNetworks(withSSID: ssid.data(using: .utf8))
                guard let target = found.first(where: { $0.ssid == ssid }) else {
                    throw WiFiError.vanished(ssid)
                }
                try iface.associate(to: target, password: password.isEmpty ? nil : password)
                return .success(())
            } catch {
                return .failure(error)
            }
        }.value

        _ = interface
        try result.get()
    }

    private func summarise(joined: ScannedNetwork?, macChanged: Bool, nameChanged: Bool) -> String {
        var parts: [String] = []
        if macChanged { parts.append("MAC now \(currentMAC)") }
        if nameChanged { parts.append("identifying as \"\(desiredDeviceName)\"") }
        if let joined { parts.append("connected to \(joined.ssid)") }
        return parts.isEmpty ? "Nothing to change." : parts.joined(separator: ", ") + "."
    }

    // MARK: - Status

    private func report(_ error: Error) {
        report(message: error.localizedDescription)
    }

    private func report(message: String) {
        status = message
        isError = true
    }
}

enum WiFiError: LocalizedError {
    case vanished(String)

    var errorDescription: String? {
        switch self {
        case .vanished(let ssid):
            return "\(ssid) disappeared before the connection could be made. Rescan and retry."
        }
    }
}
