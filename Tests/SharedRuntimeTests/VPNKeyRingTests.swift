import XCTest
import NetworkExtension
@testable import SharedRuntime

final class VPNKeyRingTests: XCTestCase {
    private func profile(_ number: Int, ip: String? = nil) -> VPNKeyRing.Profile {
        .init(info: .init(id: UUID(), name: "Key \(number)", serverIP: ip ?? "192.0.2.\(number)"),
              ovpn: "synthetic profile \(number)", dns1: "198.51.100.\(number)", dns2: "203.0.113.\(number)")
    }

    private func reload(_ ring: VPNKeyRing, over current: [String: Any] = [:]) throws -> VPNKeyRing {
        let config = try XCTUnwrap(ring.updating(current))
        let encoded = try PropertyListSerialization.data(fromPropertyList: config, format: .binary, options: 0)
        let decoded = try XCTUnwrap(PropertyListSerialization.propertyList(from: encoded, format: nil) as? [String: Any])
        let loaded = try VPNKeyRing(configuration: decoded)
        XCTAssertEqual(loaded, ring)
        return loaded
    }

    func testLegacyAndNewKeysSwitchWithoutLosingDNSOrderOrBypass() throws {
        let policy = ServiceBypassPolicy(services: [.yandex, .tbank])
        let legacy = policy.updating(["ovpnConfig": "original", "serverIP": "192.0.2.1",
                                      "dns1": "1.1.1.1", "dns2": "1.0.0.1", "extra": 7])
        var ring = try VPNKeyRing(configuration: legacy)
        let original = try XCTUnwrap(ring.active)
        XCTAssertEqual(original.name, "192.0.2.1")
        XCTAssertEqual(try VPNKeyRing(configuration: legacy).active, original)
        let second = profile(2), third = profile(3)
        try ring.add(second)
        try ring.add(third)
        XCTAssertEqual(ring.active, original)
        ring = try reload(ring, over: legacy)
        try ring.select(second.info.id)
        let config = try XCTUnwrap(ring.updating(legacy))
        XCTAssertEqual(config["serverIP"] as? String, second.info.serverIP)
        XCTAssertEqual(config["ovpnConfig"] as? String, second.ovpn)
        XCTAssertEqual(config["dns1"] as? String, second.dns1)
        XCTAssertEqual(config["dns2"] as? String, second.dns2)
        XCTAssertEqual(config["extra"] as? Int, 7)
        XCTAssertEqual(try ServiceBypassPolicy(configuration: config), policy)
        let changed = ServiceBypassPolicy(services: [.sber]).updating(config)
        ring = try VPNKeyRing(configuration: changed)
        XCTAssertEqual(ring.keys, [original, second.info, third.info])
        XCTAssertEqual(ring.active, second.info)
        try ring.select(original.id)
        let restored = try XCTUnwrap(ring.updating(changed))
        XCTAssertEqual(restored["ovpnConfig"] as? String, "original")
        XCTAssertEqual(restored["dns1"] as? String, "1.1.1.1")
        XCTAssertEqual(try ServiceBypassPolicy(configuration: restored).services, [.sber])
        _ = try reload(ring, over: restored)
    }

    func testFirstImportAndRenameDoNotDuplicateCredentials() throws {
        for initial in [nil, ["dummy": true]] as [[String: Any]?] {
            var ring = try VPNKeyRing(configuration: initial)
            XCTAssertTrue(ring.keys.isEmpty)
            let first = profile(1)
            try ring.add(first)
            XCTAssertEqual(ring.active, first.info)
            let config = try XCTUnwrap(ring.updating(initial ?? [:]))
            XCTAssertNil(config["dummy"])
            let archive = try XCTUnwrap(config[VPNKeyRing.archiveKey] as? Data)
            XCTAssertNil(archive.range(of: Data(first.ovpn.utf8)))
            let second = profile(2, ip: first.info.serverIP)
            try ring.add(second)
            try ring.rename(first.info.id, to: "  Дом  ")
            try ring.rename(second.info.id, to: "Work")
            ring = try reload(ring)
            XCTAssertEqual(ring.keys.map(\.name), ["Дом", "Work"])
            XCTAssertEqual(ring.activeID, first.info.id)
            try ring.select(second.info.id)
            XCTAssertEqual(try ring.updating([:])?["ovpnConfig"] as? String, second.ovpn)
        }
    }

    func testDeleteInactiveThenActiveThenLast() throws {
        var ring = try VPNKeyRing(configuration: nil)
        let a = profile(1), b = profile(2), c = profile(3)
        try ring.add(a)
        try ring.add(b)
        try ring.add(c)
        try ring.select(b.info.id)
        let old = try XCTUnwrap(ring.updating([:]))
        try ring.remove(c.info.id)
        ring = try reload(ring, over: old)
        XCTAssertEqual(ring.active, b.info)
        XCTAssertEqual(ring.keys, [a.info, b.info])
        try ring.remove(b.info.id)
        ring = try reload(ring, over: old)
        XCTAssertEqual(ring.active, a.info)
        XCTAssertEqual(try ring.updating(old)?["ovpnConfig"] as? String, a.ovpn)
        try ring.remove(a.info.id)
        XCTAssertNil(ring.active)
        XCTAssertNil(try ring.updating(old))
    }

    func testOnlyFirstImportOrDisconnectedProfileCanBeEdited() {
        XCTAssertTrue(VPNKeyRing.canEdit(status: nil))
        XCTAssertTrue(VPNKeyRing.canEdit(status: .disconnected))
        for status in [NEVPNStatus.invalid, .connecting, .connected, .reasserting, .disconnecting] {
            XCTAssertFalse(VPNKeyRing.canEdit(status: status))
        }
    }

    func testDifferentFallbackDNSAndDuplicateNames() throws {
        var ring = try VPNKeyRing(configuration: nil)
        let a = profile(1)
        try ring.add(a)
        let b = VPNKeyRing.Profile(info: .init(id: UUID(), name: a.info.name, serverIP: a.info.serverIP),
                                   ovpn: a.ovpn, dns1: a.dns1, dns2: "203.0.113.99")
        let saved = try ring.add(b)
        XCTAssertEqual(saved.name, "Key 1 (2)")
        XCTAssertThrowsError(try ring.rename(saved.id, to: " key 1 ")) { error in
            XCTAssertEqual(error as? VPNKeyRing.Failure, .nameInUse)
        }
        try ring.select(saved.id)
        ring = try reload(ring)
        XCTAssertEqual(ring.active, saved)
        XCTAssertEqual(try ring.updating([:])?["dns2"] as? String, b.dns2)
        XCTAssertThrowsError(try ring.add(profile(1)))
    }

    func testDuplicateLongNamesStayWithinLimit() throws {
        var ring = try VPNKeyRing(configuration: nil)
        let name = String(repeating: "Я", count: 64)
        for i in 1...3 {
            var item = profile(i)
            item.info.name = name
            try ring.add(item)
        }
        ring = try reload(ring)
        XCTAssertEqual(Set(ring.keys.map(\.name)).count, 3)
        XCTAssertEqual(ring.keys.map { $0.name.count }, [64, 64, 64])
        XCTAssertTrue(ring.keys[2].name.hasSuffix(" (3)"))
    }

    func testInvalidOperationsLeaveRingUnchanged() throws {
        var ring = try VPNKeyRing(configuration: nil)
        let a = profile(1)
        try ring.add(a)
        let initial = ring
        XCTAssertThrowsError(try ring.add(profile(1)))
        XCTAssertThrowsError(try ring.remove(UUID()))
        XCTAssertThrowsError(try ring.select(UUID()))
        XCTAssertThrowsError(try ring.rename(UUID(), to: "Other"))
        for name in ["  ", "a\nb", "vpn://example", String(repeating: "a", count: 65)] {
            XCTAssertThrowsError(try ring.rename(a.info.id, to: name))
        }
        XCTAssertEqual(initial, ring)
    }

    func testCorruptOrNewerArchiveIsNeverTreatedAsLegacy() throws {
        var ring = try VPNKeyRing(configuration: nil)
        try ring.add(profile(1))
        try ring.add(profile(2))
        var config = try XCTUnwrap(ring.updating([:]))
        let data = try XCTUnwrap(config[VPNKeyRing.archiveKey] as? Data)
        let archive = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        for (field, value) in [("version", 2), ("activeIndex", 9), ("activeIndex", -1)] {
            var broken = archive
            broken[field] = value
            config[VPNKeyRing.archiveKey] = try PropertyListSerialization.data(fromPropertyList: broken, format: .binary, options: 0)
            XCTAssertThrowsError(try VPNKeyRing(configuration: config))
        }
        config[VPNKeyRing.archiveKey] = Data()
        XCTAssertThrowsError(try VPNKeyRing(configuration: config))
        config[VPNKeyRing.archiveKey] = data
        config.removeValue(forKey: "ovpnConfig")
        XCTAssertThrowsError(try VPNKeyRing(configuration: config))
    }
}
