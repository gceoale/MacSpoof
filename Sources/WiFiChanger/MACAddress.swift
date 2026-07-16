import Foundation

/// A 6-byte hardware address.
struct MACAddress: Equatable, Hashable, CustomStringConvertible {
    let bytes: [UInt8]

    private init(checked bytes: [UInt8]) {
        self.bytes = bytes
    }

    init?(_ text: String) {
        let hex = text.lowercased().filter(\.isHexDigit)
        guard hex.count == 12 else { return nil }

        var parsed: [UInt8] = []
        var i = hex.startIndex
        while i < hex.endIndex {
            let j = hex.index(i, offsetBy: 2)
            guard let byte = UInt8(hex[i..<j], radix: 16) else { return nil }
            parsed.append(byte)
            i = j
        }

        // The low bit of the first octet marks a multicast address, which is
        // never valid as a source address and the driver will reject it.
        guard parsed[0] & 0x01 == 0 else { return nil }
        self.init(checked: parsed)
    }

    var description: String {
        bytes.map { String(format: "%02x", $0) }.joined(separator: ":")
    }

    /// First three octets, the vendor block.
    var oui: [UInt8] { Array(bytes.prefix(3)) }

    var isLocallyAdministered: Bool { bytes[0] & 0x02 != 0 }

    /// Keeps `oui` and randomises the device-specific half. Produces an address
    /// that still resolves to a real manufacturer in an OUI lookup.
    static func random(keepingOUI oui: [UInt8]) -> MACAddress {
        precondition(oui.count == 3)
        return MACAddress(checked: oui + (0..<3).map { _ in UInt8.random(in: 0...255) })
    }

    /// A fully random address flagged locally-administered, the same class of
    /// address macOS itself uses for private Wi-Fi addresses.
    static func randomLocallyAdministered() -> MACAddress {
        var first = UInt8.random(in: 0...255)
        first &= 0xFE  // unicast
        first |= 0x02  // locally administered
        return MACAddress(checked: [first] + (0..<5).map { _ in UInt8.random(in: 0...255) })
    }

    /// Real vendor blocks, for when a locally-administered address stands out.
    static let knownVendors: [(name: String, oui: [UInt8])] = [
        ("Apple", [0xd4, 0x63, 0xc0]),
        ("Intel", [0x34, 0x02, 0x86]),
        ("Samsung", [0x78, 0x1f, 0xdb]),
        ("Dell", [0xf8, 0xbc, 0x12]),
        ("Google", [0x3c, 0x28, 0x6d]),
        ("Sony", [0x00, 0x1a, 0x80]),
    ]
}
