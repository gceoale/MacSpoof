import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var manager: WiFiManager
    @EnvironmentObject private var location: LocationAuthorizer
    @EnvironmentObject private var deviceModel: DeviceModelAdvertiser

    @State private var selection: ScannedNetwork.ID?
    @State private var password: String = ""
    @State private var customModel: String = ""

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
