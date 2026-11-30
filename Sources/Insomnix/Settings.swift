import Foundation

/// What the user turned on in the menu. The values live in the user defaults.
enum Settings {
    static var keepsAwake: Bool {
        get { UserDefaults.standard.bool(forKey: "keepsAwake") }
        set { UserDefaults.standard.set(newValue, forKey: "keepsAwake") }
    }

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: ["keepsAwake": true])
    }
}
