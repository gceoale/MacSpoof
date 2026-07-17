import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var manager: WiFiManager
    @EnvironmentObject private var location: LocationAuthorizer
    @EnvironmentObject private var deviceModel: DeviceModelAdvertiser
    @EnvironmentObject private var profiles: ProfileStore

    @State private var selection: ScannedNetwork.ID?
    @State private var password: String = ""
    @State private var customModel: String = ""
    @State private var showSaveSheet = false
    @State private var newProfileName = ""

    private var selectedNetwork: ScannedNetwork? {
        manager.networks.first { $0.id == selection }
    }

    var body: some View {
        VStack(spacing: 0) {
            if !location.isAuthorized {
                locationBanner
                Divider()
            }
            HSplitView {
                networkList
                    .frame(minWidth: 300)
                identityPanel
                    .frame(minWidth: 380)
            }
        }
        .safeAreaInset(edge: .bottom) { statusBar }
        .sheet(isPresented: $showSaveSheet) { saveSheet }
    }

    private var saveSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Save current configuration").font(.headline)
            Text("Snapshots what's live right now so you can re-apply it in one click.")
                .font(.caption)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 3) {
                Label("MAC \(manager.currentMAC)", systemImage: "number")
                Label("Name \"\(SystemIdentity.currentDeviceName())\"", systemImage: "tag")
                Label(deviceModel.advertisedModel.map { "Model \($0)" } ?? "Not advertising a model",
                      systemImage: "dot.radiowaves.left.and.right")
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            TextField("Profile name", text: $newProfileName)
                .textFieldStyle(.roundedBorder)
                .onSubmit(commitSave)

            HStack {
                Spacer()
                Button("Cancel") { showSaveSheet = false }
                    .keyboardShortcut(.cancelAction)
                Button("Save") { commitSave() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(newProfileName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 360)
    }

    private func commitSave() {
        let name = newProfileName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        captureCurrent(named: name)
        showSaveSheet = false
    }

    // MARK: - Location

    private var locationBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "location.slash.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Location access needed to see network names")
                    .font(.subheadline).fontWeight(.medium)
                Text(location.explanation)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if location.canPrompt {
                Button("Allow") { location.request() }
            } else {
                Button("Open Settings") { location.openSettings() }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.12))
    }

    // MARK: - Networks

    private var networkList: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Networks").font(.headline)
                Spacer()
                Button {
                    Task { await manager.scan() }
                } label: {
                    if manager.isScanning {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .disabled(manager.isScanning)
                .help("Rescan")
            }
            .padding(12)

            Divider()

            List(manager.networks, selection: $selection) { network in
                HStack(spacing: 10) {
                    Image(systemName: "wifi", variableValue: Double(network.bars) / 4)
                        .foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(network.ssid)
                            .fontWeight(manager.connectedSSID == network.ssid ? .semibold : .regular)
                        Text("\(network.security) · ch \(network.channel) · \(network.rssi) dBm")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if manager.connectedSSID == network.ssid {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    } else if network.security != "Open" {
                        Image(systemName: "lock.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
                .tag(network.id)
            }
            .listStyle(.inset)
        }
    }

    // MARK: - Identity

    private var identityPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Identity")
                    .font(.headline)

                interfaceSummary

                VStack(alignment: .leading, spacing: 6) {
                    Text("Device name").font(.subheadline).fontWeight(.medium)
                    TextField("Device name", text: $manager.desiredDeviceName)
                        .textFieldStyle(.roundedBorder)
                    Text("Sent to the router as the DHCP hostname. Appears on the router's client list as \(SystemIdentity.sanitizedHostName(manager.desiredDeviceName)).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("MAC address").font(.subheadline).fontWeight(.medium)
                    TextField("aa:bb:cc:dd:ee:ff", text: $manager.desiredMAC)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(macFieldValid ? Color.primary : Color.red)

                    HStack(spacing: 8) {
                        Button("Random (Apple)") { manager.randomizeKeepingVendor() }
                        Button("Random (any)") { manager.randomizeFully() }
                        Menu("Vendor") {
                            ForEach(MACAddress.knownVendors, id: \.name) { vendor in
                                Button(vendor.name) { manager.randomize(vendor: vendor) }
                            }
                        }
                        .frame(width: 90)
                    }
                    .controlSize(.small)

                    Button("Restore hardware address") { manager.restorePermanent() }
                        .controlSize(.small)
                        .disabled(manager.desiredMAC == manager.permanentMAC)
                }

                Divider()

                deviceModelSection

                Divider()

                profilesSection

                if selectedNetwork?.security != "Open", selection != nil {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Password").font(.subheadline).fontWeight(.medium)
                        SecureField("Network password", text: $password)
                            .textFieldStyle(.roundedBorder)
                    }
                }

                Spacer(minLength: 0)

                Button {
                    Task {
                        await manager.apply(connectingTo: selectedNetwork, password: password)
                    }
                } label: {
                    HStack {
                        if manager.isApplying { ProgressView().controlSize(.small) }
                        Text(applyLabel)
                    }
                    .frame(maxWidth: .infinity)
                }
                .keyboardShortcut(.defaultAction)
                .controlSize(.large)
                .disabled(manager.isApplying || !macFieldValid)
            }
            .padding(16)
        }
    }

    private var profilesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Profiles").font(.subheadline).fontWeight(.medium)

            HStack(spacing: 6) {
                Button {
                    newProfileName = ""
                    showSaveSheet = true
                } label: {
                    Label("Save current configuration", systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity)
                }
                Button(role: .destructive) {
                    Task { await turnSpooferOff() }
                } label: {
                    Label("Turn spoofer off", systemImage: "power")
                        .frame(maxWidth: .infinity)
                }
                .disabled(manager.isApplying || !isSpoofing)
                .help("Reverts MAC to hardware and stops advertising a model. Leaves device name alone.")
            }
            .controlSize(.small)

            if profiles.profiles.isEmpty {
                Text("No saved profiles yet. \"Save current configuration\" snapshots the live MAC, device name, and advertised model.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(profiles.profiles) { profile in
                    HStack(spacing: 8) {
                        Image(systemName: "person.crop.square")
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(profile.name).font(.caption).fontWeight(.medium)
                            Text(summary(of: profile))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Button("Apply") { Task { await apply(profile) } }
                            .controlSize(.small)
                            .disabled(manager.isApplying)
                        Button {
                            profiles.remove(profile)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .controlSize(.small)
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                    }
                    .padding(6)
                    .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 6))
                }
            }

        }
    }

    /// True when the app currently has *active* spoofs to turn off. The device
    /// name is a persisted system setting, not an active spoof, so it doesn't
    /// count here — the button would be misleading if renaming enabled it.
    private var isSpoofing: Bool {
        manager.isSpoofed || deviceModel.advertisedModel != nil
    }

    private func summary(of profile: NetworkProfile) -> String {
        var parts: [String] = []
        if let mac = profile.mac { parts.append("MAC \(mac)") }
        if let name = profile.deviceName { parts.append("\"\(name)\"") }
        if let model = profile.advertisedModel { parts.append("as \(model)") }
        return parts.isEmpty ? "no changes" : parts.joined(separator: " · ")
    }

    // MARK: - Profile actions

    private func apply(_ profile: NetworkProfile) async {
        if let mac = profile.mac { manager.desiredMAC = mac }
        if let name = profile.deviceName { manager.desiredDeviceName = name }
        await manager.apply(connectingTo: nil, password: "")
        guard !manager.isError else { return }

        if let model = profile.advertisedModel {
            deviceModel.advertise(model: model, instanceName: profile.deviceName ?? manager.desiredDeviceName)
        } else {
            deviceModel.stop()
        }
    }

    private func turnSpooferOff() async {
        deviceModel.stop()
        // Only touch identity (and thus prompt for the admin password) if the
        // MAC actually needs reverting; the model advertisement stops in-process.
        if manager.isSpoofed {
            manager.desiredMAC = manager.permanentMAC
            await manager.apply(connectingTo: nil, password: "")
        }
    }

    private func captureCurrent(named name: String) {
        let profile = NetworkProfile(
            name: name,
            mac: manager.currentMAC == "—" ? nil : manager.currentMAC,
            deviceName: SystemIdentity.currentDeviceName(),
            advertisedModel: deviceModel.advertisedModel
        )
        profiles.add(profile)
    }

    private var deviceModelSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Device type on scanners").font(.subheadline).fontWeight(.medium)
                Spacer()
                if deviceModel.isAdvertising {
                    Label("Live", systemImage: "dot.radiowaves.left.and.right")
                        .font(.caption)
                        .foregroundStyle(.green)
                }
            }

            Text("Broadcasts a Bonjour model so scanners (Fing, router pages) show a different device. Best with macOS Sharing off.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 6)], spacing: 6) {
                ForEach(DeviceModelAdvertiser.presets) { preset in
                    Button {
                        deviceModel.advertise(model: preset.model, instanceName: manager.desiredDeviceName)
                    } label: {
                        Label(preset.label, systemImage: preset.symbol)
                            .font(.caption)
                            .frame(maxWidth: .infinity)
                            .lineLimit(1)
                    }
                    .tint(deviceModel.advertisedModel == preset.model ? .accentColor : nil)
                }
            }
            .controlSize(.small)

            HStack(spacing: 6) {
                TextField("Custom model id", text: $customModel)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.caption, design: .monospaced))
                Button("Set") {
                    deviceModel.advertise(model: customModel, instanceName: manager.desiredDeviceName)
                }
                .disabled(customModel.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .controlSize(.small)

            if deviceModel.isAdvertising {
                Button("Stop advertising", role: .destructive) { deviceModel.stop() }
                    .controlSize(.small)
            }
        }
    }

    private var interfaceSummary: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent("Interface", value: manager.interfaceName)
            LabeledContent("Current MAC") {
                Text(manager.currentMAC)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(manager.isSpoofed ? .orange : .secondary)
            }
            LabeledContent("Hardware MAC") {
                Text(manager.permanentMAC)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
        }
        .font(.caption)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
    }

    private var macFieldValid: Bool {
        MACAddress(manager.desiredMAC) != nil
    }

    private var applyLabel: String {
        if let network = selectedNetwork {
            return "Apply & Connect to \(network.ssid)"
        }
        return "Apply Identity"
    }

    // MARK: - Status

    private var statusBar: some View {
        HStack(spacing: 8) {
            if !manager.status.isEmpty {
                Image(systemName: manager.isError ? "exclamationmark.triangle.fill" : "info.circle")
                    .foregroundStyle(manager.isError ? .orange : .secondary)
                Text(manager.status)
                    .font(.caption)
                    .foregroundStyle(manager.isError ? .primary : .secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.bar)
    }
}
