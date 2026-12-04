import Foundation
import Security

enum Keychain {
    static func set(_ value: String, for key: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrAccount as String: key]
        SecItemDelete(q as CFDictionary)
        var add = q
        add[kSecValueData as String] = Data(value.utf8)
        SecItemAdd(add as CFDictionary, nil)
    }
    static func get(_ key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrAccount as String: key,
                                kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
}

final class Settings: ObservableObject {
    @Published var ip: String { didSet { UserDefaults.standard.set(ip, forKey: "ip") } }
    @Published var user: String { didSet { UserDefaults.standard.set(user, forKey: "user") } }
    @Published var password: String { didSet { Keychain.set(password, for: "routerPassword") } }
    @Published var vendor: Vendor { didSet { UserDefaults.standard.set(vendor.rawValue, forKey: "vendor") } }
    @Published var deviceName: String { didSet { UserDefaults.standard.set(deviceName, forKey: "deviceName") } }

    init() {
        ip = UserDefaults.standard.string(forKey: "ip") ?? "192.168.100.1"
        user = UserDefaults.standard.string(forKey: "user") ?? ""
        password = Keychain.get("routerPassword") ?? ""
        deviceName = UserDefaults.standard.string(forKey: "deviceName") ?? ""
        vendor = Vendor(rawValue: UserDefaults.standard.string(forKey: "vendor") ?? "") ?? .auto
    }
}
