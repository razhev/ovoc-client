import Foundation
import NetworkExtension

/// Only this projection reaches the list, never the certificates or private key.
struct VPNKeyInfo: Identifiable, Equatable, Codable {
    let id: UUID
    var name: String
    let serverIP: String
}

/// The extension still reads just the active profile from the original fields.
/// Store the other profiles in the same preferences transaction, without a
/// second copy of the active credentials or the original vpn:// text.
struct VPNKeyRing: Equatable {
    struct Profile: Codable, Equatable {
        var info: VPNKeyInfo
        let ovpn: String
        let dns1: String
        let dns2: String
    }

    private struct Archive: Codable {
        let version: Int
        let activeIndex: Int
        let activeID: UUID
        let activeName: String
        let inactive: [Profile]
    }

    enum Failure: Error {
        case invalidArchive, missingKey, invalidName, duplicate, nameInUse
    }

    /// No manager yet is the first import. With a profile, fail closed even
    /// for new system states and wait for disconnection to finish.
    static func canEdit(status: NEVPNStatus?) -> Bool {
        status == nil || status == .disconnected
    }

    static let archiveKey = "savedVPNKeys"
    private var profiles: [Profile] = []
    private(set) var activeID: UUID?
    var keys: [VPNKeyInfo] { profiles.map(\.info) }
    var active: VPNKeyInfo? { profiles.first { $0.info.id == activeID }?.info }

    init(configuration: [String: Any]?) throws {
        guard let config = configuration else { return }
        let raw = config[Self.archiveKey]
        if raw == nil && config[TunnelConfigKeys.ovpnConfig] == nil { return }
        guard let ovpn = config[TunnelConfigKeys.ovpnConfig] as? String, !ovpn.isEmpty,
              let ip = config[TunnelConfigKeys.serverIP] as? String, !ip.isEmpty,
              let dns1 = config[TunnelConfigKeys.dns1] as? String,
              let dns2 = config[TunnelConfigKeys.dns2] as? String else { throw Failure.invalidArchive }

        let info: VPNKeyInfo
        let index: Int
        if let raw {
            guard let data = raw as? Data,
                  let archive = try? PropertyListDecoder().decode(Archive.self, from: data),
                  archive.version == 1, (0...archive.inactive.count).contains(archive.activeIndex)
            else { throw Failure.invalidArchive }
            profiles = archive.inactive
            index = archive.activeIndex
            info = VPNKeyInfo(id: archive.activeID, name: archive.activeName, serverIP: ip)
        } else {
            // Legacy profiles have neither a name nor an ID. A fixed ID keeps
            // selection stable across reloads before the first explicit edit.
            info = VPNKeyInfo(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
                              name: ip, serverIP: ip)
            index = 0
        }
        profiles.insert(Profile(info: info, ovpn: ovpn, dns1: dns1, dns2: dns2), at: index)
        guard Set(keys.map(\.id)).count == profiles.count, profiles.allSatisfy(Self.isValid)
        else { throw Failure.invalidArchive }
        activeID = info.id
    }

    static func validName(_ input: String) -> String? {
        let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...64).contains(name.count), name.rangeOfCharacter(from: .controlCharacters) == nil,
              !name.localizedCaseInsensitiveContains("vpn://") else { return nil }
        return name
    }

    private static func isValid(_ profile: Profile) -> Bool {
        !profile.ovpn.isEmpty && !profile.info.serverIP.isEmpty &&
            validName(profile.info.name) == profile.info.name && !profile.dns1.isEmpty && !profile.dns2.isEmpty
    }

    private func nameInUse(_ name: String, except id: UUID) -> Bool {
        profiles.contains { $0.info.id != id && $0.info.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    @discardableResult
    mutating func add(_ profile: Profile) throws -> VPNKeyInfo {
        guard Self.isValid(profile) else { throw Failure.invalidArchive }
        guard !profiles.contains(where: {
            $0.info.id == profile.info.id ||
                ($0.ovpn == profile.ovpn && $0.info.serverIP == profile.info.serverIP &&
                 $0.dns1 == profile.dns1 && $0.dns2 == profile.dns2)
        })
        else { throw Failure.duplicate }
        var saved = profile
        var number = 2
        while nameInUse(saved.info.name, except: saved.info.id) {
            let suffix = " (\(number))"
            saved.info.name = String(profile.info.name.prefix(64 - suffix.count)) + suffix
            number += 1
        }
        profiles.append(saved)
        if activeID == nil { activeID = saved.info.id }
        return saved.info
    }

    mutating func select(_ id: UUID) throws {
        guard profiles.contains(where: { $0.info.id == id }) else { throw Failure.missingKey }
        activeID = id
    }

    mutating func rename(_ id: UUID, to input: String) throws {
        guard let name = Self.validName(input) else { throw Failure.invalidName }
        guard let index = profiles.firstIndex(where: { $0.info.id == id }) else { throw Failure.missingKey }
        guard !nameInUse(name, except: id) else { throw Failure.nameInUse }
        profiles[index].info.name = name
    }

    mutating func remove(_ id: UUID) throws {
        guard let index = profiles.firstIndex(where: { $0.info.id == id }) else { throw Failure.missingKey }
        profiles.remove(at: index)
        if activeID == id { activeID = profiles.first?.info.id }
    }

    /// nil means remove the VPN profile, never save a connectable dummy.
    func updating(_ current: [String: Any]) throws -> [String: Any]? {
        guard !profiles.isEmpty else { return nil }
        guard let index = profiles.firstIndex(where: { $0.info.id == activeID }) else {
            throw Failure.missingKey
        }
        var rest = profiles
        let selected = rest.remove(at: index)
        let archive = Archive(version: 1, activeIndex: index, activeID: selected.info.id,
                              activeName: selected.info.name, inactive: rest)
        var config = current
        config.removeValue(forKey: "dummy")
        config[Self.archiveKey] = try PropertyListEncoder().encode(archive)
        config[TunnelConfigKeys.ovpnConfig] = selected.ovpn
        config[TunnelConfigKeys.serverIP] = selected.info.serverIP
        config[TunnelConfigKeys.dns1] = selected.dns1
        config[TunnelConfigKeys.dns2] = selected.dns2
        return config
    }
}
