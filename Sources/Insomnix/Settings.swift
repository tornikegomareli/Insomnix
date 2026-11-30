import Foundation

/// What the user turned on in the menu. The values live in the user defaults.
enum Settings {
    static var keepsAwake: Bool {
        get { UserDefaults.standard.bool(forKey: "keepsAwake") }
        set { UserDefaults.standard.set(newValue, forKey: "keepsAwake") }
    }

    /// Off lets the display sleep while the Mac itself stays awake.
    static var keepsDisplayOn: Bool {
        get { UserDefaults.standard.bool(forKey: "keepsDisplayOn") }
        set { UserDefaults.standard.set(newValue, forKey: "keepsDisplayOn") }
    }

    /// The pixel game behind the lock screen.
    static var showsAgents: Bool {
        get { UserDefaults.standard.bool(forKey: "showsAgents") }
        set { UserDefaults.standard.set(newValue, forKey: "showsAgents") }
    }

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: ["keepsAwake": true, "keepsDisplayOn": true, "showsAgents": true])
    }
}
