import AppKit
import Security
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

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
        tabs.addTabViewItem(Self.tab("Ignored Apps", symbol: "eye.slash", IgnoredAppsPane()))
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

private struct IgnoredAppsPane: View {
    @State private var bundleIDs = IgnoredApps.bundleIDs

    private var ignoredApps: [IgnoredApp] {
        bundleIDs.map { IgnoredApp(bundleIdentifier: $0) }
    }

    var body: some View {
        Form {
            Section {
                if ignoredApps.isEmpty {
                    Text("No ignored apps")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(ignoredApps) { app in
                        IgnoredAppRow(app: app) {
                            remove(app.bundleIdentifier)
                        }
                    }
                }

                Button {
                    addApps()
                } label: {
                    Label("Add App…", systemImage: "plus")
                }
            } header: {
                Text("Ignored Apps")
            } footer: {
                Text("Windows from ignored apps are hidden from CmdTab. Cmd-Tab is left to macOS in fullscreen Spaces and ignored apps.")
            }
        }
    }

    private func addApps() {
        let panel = NSOpenPanel()
        panel.title = "Ignore Apps"
        panel.message = "Choose apps whose windows should be hidden from CmdTab."
        panel.prompt = "Add"
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK else { return }

        let added = panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
        let newIDs = added.filter { !bundleIDs.contains($0) }
        guard !newIDs.isEmpty else { return }
        bundleIDs += newIDs
        save()
    }

    private func remove(_ bundleID: String) {
        bundleIDs.removeAll { $0 == bundleID }
        save()
    }

    private func save() {
        IgnoredApps.bundleIDs = bundleIDs
    }
}

private struct IgnoredApp: Identifiable {
    let bundleIdentifier: String
    let name: String
    let icon: NSImage?

    var id: String { bundleIdentifier }

    init(bundleIdentifier: String) {
        self.bundleIdentifier = bundleIdentifier
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            name = bundleIdentifier
            icon = nil
            return
        }
        let bundle = Bundle(url: url)
        name = bundle?.localizedInfoDictionary?["CFBundleDisplayName"] as? String
            ?? bundle?.localizedInfoDictionary?["CFBundleName"] as? String
            ?? bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? url.deletingPathExtension().lastPathComponent
        icon = NSWorkspace.shared.icon(forFile: url.path)
    }
}

private struct IgnoredAppRow: View {
    let app: IgnoredApp
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            if let icon = app.icon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 24, height: 24)
            } else {
                Image(systemName: "app.dashed")
                    .font(.system(size: 18))
                    .frame(width: 24, height: 24)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(app.name)
                    .lineLimit(1)
                Text(app.bundleIdentifier)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 0)

            Button(action: onRemove) {
                Image(systemName: "minus.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Stop ignoring \(app.name)")
            .accessibilityLabel("Remove \(app.name)")
        }
        .frame(height: 40)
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
                Button("Check for Updates…") {
                    UpdateController.shared.checkForUpdates()
                }
            }
        }
    }
}
