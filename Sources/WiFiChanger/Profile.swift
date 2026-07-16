import Foundation

/// A saved identity snapshot. A nil field means "leave that alone" when applied,
/// except `advertisedModel`: nil there means "stop advertising".
struct NetworkProfile: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var mac: String?
    var deviceName: String?
    var advertisedModel: String?
    /// True for the built-in "Real hardware" entry, which can't be deleted.
    var isBuiltIn: Bool = false
}

@MainActor
final class ProfileStore: ObservableObject {
    @Published var profiles: [NetworkProfile] = []

    /// The device name to restore to. Not recoverable from a system that's
    /// already been renamed, so it's persisted and user-editable.
    @Published var originalDeviceName: String {
        didSet { save() }
    }

    private let fileURL: URL

    init(fallbackOriginalName: String) {
        let support = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WiFiChanger", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        fileURL = support.appendingPathComponent("profiles.json")

        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode(Stored.self, from: data) {
            profiles = saved.profiles
            originalDeviceName = saved.originalDeviceName
        } else {
            originalDeviceName = fallbackOriginalName
        }
    }

    private struct Stored: Codable {
        var profiles: [NetworkProfile]
        var originalDeviceName: String
    }

    func save() {
        let stored = Stored(profiles: profiles, originalDeviceName: originalDeviceName)
        if let data = try? JSONEncoder().encode(stored) {
            try? data.write(to: fileURL)
        }
    }

    func add(_ profile: NetworkProfile) {
        profiles.append(profile)
        save()
    }

    func remove(_ profile: NetworkProfile) {
        guard !profile.isBuiltIn else { return }
        profiles.removeAll { $0.id == profile.id }
        save()
    }
}
