import Foundation

struct DeviceModelPreset: Identifiable, Hashable {
    let id = UUID()
    let label: String
    /// The Bonjour `model=` value. Apple model identifiers make scanners show
    /// that exact device with its icon; arbitrary strings show as generic.
    let model: String
    let symbol: String
}

/// Publishes a `_device-info._tcp` Bonjour record with a chosen `model=`, which
/// is what network scanners (Fing, router UIs, other Apple devices) read to
/// decide the device type and icon. Runs entirely in userspace, no root.
///
/// This does NOT rewrite the system's own advertisement (that comes from
/// hw.model via IOKit and needs SIP disabled). It works cleanly only while
/// macOS Sharing is off, so the system isn't publishing a competing record for
/// the same host. See README.
@MainActor
final class DeviceModelAdvertiser: NSObject, ObservableObject {
    @Published private(set) var advertisedModel: String?
    @Published private(set) var status: String = ""
    @Published private(set) var isError = false

    private var service: NetService?

    static let presets: [DeviceModelPreset] = [
        .init(label: "iPhone 15 Pro", model: "iPhone16,1", symbol: "iphone"),
        .init(label: "iPad Pro", model: "iPad16,3", symbol: "ipad"),
        .init(label: "MacBook Pro", model: "Mac15,3", symbol: "laptopcomputer"),
        .init(label: "Apple TV 4K", model: "AppleTV14,1", symbol: "appletv"),
        .init(label: "HomePod", model: "AudioAccessory5,1", symbol: "homepod"),
        .init(label: "Apple Watch", model: "Watch7,1", symbol: "applewatch"),
        .init(label: "Raspberry Pi", model: "RaspberryPi", symbol: "pc"),
    ]

    var isAdvertising: Bool { advertisedModel != nil }

    /// The instance name should match the host so scanners attribute the record
    /// to this machine rather than treating it as a separate device.
    func advertise(model: String, instanceName: String) {
        stop()

        let trimmed = model.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }

        let name = instanceName.isEmpty ? "Mac" : instanceName
        // Port is required but irrelevant: nothing connects, scanners read the
        // TXT record only.
        let service = NetService(domain: "local.", type: "_device-info._tcp.", name: name, port: 9)
        service.delegate = self

        let txt = NetService.data(fromTXTRecord: ["model": Data(trimmed.utf8)])
        service.setTXTRecord(txt)

        self.service = service
        status = "Publishing model \(trimmed)…"
        isError = false
        service.publish()
    }

    func stop() {
        service?.stop()
        service = nil
        advertisedModel = nil
    }
}

extension DeviceModelAdvertiser: @preconcurrency NetServiceDelegate {
    func netServiceDidPublish(_ sender: NetService) {
        if let txt = sender.txtRecordData(),
           let modelData = NetService.dictionary(fromTXTRecord: txt)["model"],
           let model = String(data: modelData, encoding: .utf8) {
            advertisedModel = model
            status = "Advertising as \(model). Scanners will see this device type until you stop or quit."
        } else {
            advertisedModel = "?"
            status = "Advertising."
        }
        isError = false
    }

    func netService(_ sender: NetService, didNotPublish errorDict: [String: NSNumber]) {
        advertisedModel = nil
        let code = errorDict[NetService.errorCode]?.intValue ?? 0
        status = "Could not publish the model record (error \(code))."
        isError = true
    }
}
