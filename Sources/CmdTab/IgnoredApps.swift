import AppKit

enum IgnoredApps {
    static let defaultsKey = "ignoredAppBundleIDs"
    static let defaultBundleIDs = ["com.apple.ScreenSharing"]

    static var bundleIDs: [String] {
        get {
            UserDefaults.standard.stringArray(forKey: defaultsKey) ?? defaultBundleIDs
        }
        set {
            UserDefaults.standard.set(newValue, forKey: defaultsKey)
        }
    }

    static var bundleIDSet: Set<String> {
        Set(bundleIDs)
    }

    static func contains(_ application: NSRunningApplication?) -> Bool {
        guard let bundleIdentifier = application?.bundleIdentifier else { return false }
        return bundleIDSet.contains(bundleIdentifier)
    }
}
