import Foundation

/// Reads and writes the two things a router sees about this machine: the
/// interface's hardware address, and the hostname sent in the DHCP request.
enum SystemIdentity {

    // MARK: - Interface discovery

    /// The BSD name of the Wi-Fi port. This is `en1` on a Mac mini (where `en0`
    /// is Ethernet) and `en0` on most laptops, so never hardcode it.
    static func wifiInterface() throws -> String {
        let output = try Shell.run("/usr/sbin/networksetup", ["-listallhardwareports"])
        let lines = output.components(separatedBy: .newlines)

        for (index, line) in lines.enumerated() where line.hasPrefix("Hardware Port: Wi-Fi") {
            for following in lines[(index + 1)...] {
                if following.hasPrefix("Device: ") {
                    return String(following.dropFirst("Device: ".count))
                        .trimmingCharacters(in: .whitespaces)
                }
                if following.hasPrefix("Hardware Port:") { break }
            }
        }
        throw IdentityError.noWiFiInterface
    }

    // MARK: - MAC address

    /// The address currently in use, which reflects any spoof already applied.
    static func currentMAC(interface: String) throws -> MACAddress {
        let output = try Shell.run("/sbin/ifconfig", [interface])
        for line in output.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("ether ") else { continue }
            let value = trimmed.dropFirst("ether ".count).trimmingCharacters(in: .whitespaces)
            if let mac = MACAddress(value) { return mac }
        }
        throw IdentityError.macUnreadable(interface)
    }

    /// The address burned into the hardware. `networksetup` reads this from
    /// IOKit rather than the live interface, so it survives a spoof and is what
    /// we restore to.
    static func permanentMAC() throws -> MACAddress {
        let output = try Shell.run("/usr/sbin/networksetup", ["-listallhardwareports"])
        let lines = output.components(separatedBy: .newlines)

        for (index, line) in lines.enumerated() where line.hasPrefix("Hardware Port: Wi-Fi") {
            for following in lines[(index + 1)...] {
                if following.hasPrefix("Ethernet Address: ") {
                    let value = String(following.dropFirst("Ethernet Address: ".count))
                    if let mac = MACAddress(value.trimmingCharacters(in: .whitespaces)) { return mac }
                }
                if following.hasPrefix("Hardware Port:") { break }
            }
        }
        throw IdentityError.noWiFiInterface
    }

    // MARK: - Device name

    static func currentDeviceName() -> String {
        (try? Shell.run("/usr/sbin/scutil", ["--get", "ComputerName"]))?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    /// DNS/Bonjour names allow only alphanumerics and hyphens, so "Alina's Mac"
    /// has to become "Alinas-Mac" for LocalHostName even though ComputerName
    /// keeps the pretty form.
    static func sanitizedHostName(_ name: String) -> String {
        let mapped = name.map { character -> Character in
            character.isLetter || character.isNumber ? character : "-"
        }
        let collapsed = String(mapped)
            .components(separatedBy: "-")
            .filter { !$0.isEmpty }
            .joined(separator: "-")
        return collapsed.isEmpty ? "Mac" : String(collapsed.prefix(63))
    }

    // MARK: - Applying

    /// Builds the root script for the requested changes. Returns nil when there
    /// is nothing to do, so the caller can skip the password prompt entirely.
    static func applyScript(interface: String, mac: MACAddress?, deviceName: String?) -> String? {
        var steps: [String] = []

        if let mac {
            steps.append("/sbin/ifconfig \(interface) ether \(mac)")
        }
        if let deviceName, !deviceName.isEmpty {
            let local = sanitizedHostName(deviceName)
            steps.append("/usr/sbin/scutil --set ComputerName '\(shellQuoted(deviceName))'")
            steps.append("/usr/sbin/scutil --set LocalHostName '\(shellQuoted(local))'")
            steps.append("/usr/sbin/scutil --set HostName '\(shellQuoted(deviceName))'")
            steps.append("/usr/bin/dscacheutil -flushcache")
        }

        return steps.isEmpty ? nil : steps.joined(separator: " && ")
    }

    private static func shellQuoted(_ value: String) -> String {
        value.replacingOccurrences(of: "'", with: "'\\''")
    }
}

enum IdentityError: LocalizedError {
    case noWiFiInterface
    case macUnreadable(String)
    case macRejected(requested: MACAddress, actual: MACAddress)

    var errorDescription: String? {
        switch self {
        case .noWiFiInterface:
            return "No Wi-Fi hardware port found."
        case .macUnreadable(let interface):
            return "Could not read the MAC address of \(interface)."
        case .macRejected(let requested, let actual):
            return """
            The Wi-Fi driver rejected the new MAC address. Asked for \(requested), \
            interface still reports \(actual). Apple Silicon Wi-Fi drivers often refuse \
            SIOCSIFLLADDR outright. See the README for the supported alternative.
            """
        }
    }
}
