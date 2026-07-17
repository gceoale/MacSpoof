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

    private let fileURL: URL

    init() {
        let support = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MacSpoof", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        fileURL = support.appendingPathComponent("profiles.json")

        // Also read the legacy WiFiChanger location for a one-shot migration,
        // so anyone who saved profiles under the old name doesn't lose them.
        let legacy = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WiFiChanger/profiles.json")

        for candidate in [fileURL, legacy] {
            if let data = try? Data(contentsOf: candidate),
               let decoded = try? JSONDecoder().decode(Stored.self, from: data) {
                profiles = decoded.profiles
                break
            }
        }
    }

    private struct Stored: Codable {
        var profiles: [NetworkProfile]
    }

    func save() {
        if let data = try? JSONEncoder().encode(Stored(profiles: profiles)) {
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
