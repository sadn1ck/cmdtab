import AppKit
import Security
import ServiceManagement
import SwiftUI

enum AppInfo {
    static var version: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
        if let build, build != short { return "\(short) (\(build))" }
        return short
    }

    static var signingAuthority: String {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL, [], &staticCode) == errSecSuccess,
              let code = staticCode else { return "Unknown" }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let dict = info as? [String: Any] else { return "Unsigned" }
        if let certs = dict[kSecCodeInfoCertificates as String] as? [SecCertificate], let leaf = certs.first {
            var commonName: CFString?
            if SecCertificateCopyCommonName(leaf, &commonName) == errSecSuccess, let name = commonName as String? {
                return name
            }
        }
        return "Ad-hoc"
    }
}

@MainActor
final class SettingsWindowController: NSWindowController {
    init() {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        tabs.addTabViewItem(Self.tab("General", symbol: "gearshape", GeneralPane()))
        tabs.addTabViewItem(Self.tab("Shortcuts", symbol: "keyboard", ShortcutsPane()))
        tabs.addTabViewItem(Self.tab("About", symbol: "info.circle", AboutPane()))

        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    private static func tab(_ label: String, symbol: String, _ pane: some View) -> NSTabViewItem {
        let controller = NSHostingController(rootView: pane.formStyle(.grouped).scrollDisabled(true).frame(width: 460))
        controller.sizingOptions = .preferredContentSize
        controller.title = label
        let item = NSTabViewItem(viewController: controller)
        item.label = label
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        return item
    }
}

private struct GeneralPane: View {
    @AppStorage(AppSettings.switcherGlassStyleDefaultsKey)
    private var switcherGlassStyle = AppSettings.defaultSwitcherGlassStyle.rawValue
    @AppStorage(AppSettings.liveSwitchDefaultsKey) private var liveSwitch = false
    @AppStorage(AppSettings.mouseSelectionDefaultsKey)
    private var mouseSelection = AppSettings.defaultMouseSelectionEnabled
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var accessibilityTrusted = PermissionManager.shared.isAccessibilityTrusted

    var body: some View {
        Form {
            Section("Switcher") {
                Picker("Glass", selection: $switcherGlassStyle) {
                    ForEach(SwitcherGlassStyle.allCases) { style in
                        Text(style.label).tag(style.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                Toggle(isOn: $liveSwitch) {
                    Text("Live preview")
                    Text("Bring each highlighted window forward while cycling")
                }
                Toggle(isOn: $mouseSelection) {
                    Text("Select on hover")
                    Text("Highlight the row under the pointer")
                }
            }

            Section("System") {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        // On failure, the toggle snaps back to the real status.
                        try? enabled ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                        launchAtLogin = SMAppService.mainApp.status == .enabled
                    }
                LabeledContent("Accessibility") {
                    if accessibilityTrusted {
                        Label("Granted", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Button("Grant Access…") {
                            PermissionManager.shared.openAccessibilitySettings()
                        }
                    }
                }
            }
        }
        // Permission changes happen in System Settings, so re-check on return.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            accessibilityTrusted = PermissionManager.shared.isAccessibilityTrusted
        }
    }
}

private struct ShortcutsPane: View {
    var body: some View {
        Form {
            Section("Open the switcher") {
                LabeledContent("All windows", value: "⌘⇥")
                LabeledContent("Front app's windows", value: "⌘`")
            }
            Section("While it is open") {
                LabeledContent("Next / previous", value: "⇥  ⇧⇥")
                LabeledContent("Move selection", value: "↑  ↓")
                LabeledContent("Switch", value: "Release ⌘ or ↩")
                LabeledContent("Cancel", value: "esc")
                LabeledContent("Close window", value: "⌘W")
                LabeledContent("Minimize window", value: "⌘M")
                LabeledContent("Hide app", value: "⌘H")
                LabeledContent("Quit app", value: "⌘Q")
            }
        }
    }
}

private struct AboutPane: View {
    var body: some View {
        Form {
            Section {
                LabeledContent("Version", value: AppInfo.version)
                LabeledContent("Bundle ID", value: Bundle.main.bundleIdentifier ?? "—")
                LabeledContent("Signed by", value: AppInfo.signingAuthority)
                LabeledContent("Source") {
                    Link("github.com/sadn1ck/cmdtab", destination: URL(string: "https://github.com/sadn1ck/cmdtab")!)
                }
            }
        }
    }
}
