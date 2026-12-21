import ApplicationServices

struct PasteAccess: Equatable {
    var accessibility = false
    var canPaste = false

    static func check() -> Self {
        let trusted = AXIsProcessTrusted()
        return Self(accessibility: trusted, canPaste: trusted || CGPreflightPostEventAccess())
    }

    static func request() {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        if !AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary) { return }
        if !CGPreflightPostEventAccess() { _ = CGRequestPostEventAccess() }
    }

    var label: String {
        if canPaste { return "已授权" }
        return "未授权"
    }

    var menuTitle: String { "辅助功能设置…（\(label)）" }

    func pasteUsingMenu(in pid: pid_t) -> Bool {
        guard accessibility else { return false }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        guard let bar = value(kAXMenuBarAttribute, in: app), CFGetTypeID(bar) == AXUIElementGetTypeID() else { return false }
        let menuBar = unsafeDowncast(bar, to: AXUIElement.self)
        for heading in children(of: menuBar) {
            for menu in children(of: heading) {
                for item in children(of: menu) {
                    guard (value(kAXMenuItemCmdCharAttribute, in: item) as? String)?.lowercased() == "v",
                          value(kAXMenuItemCmdModifiersAttribute, in: item) as? Int == 0,
                          value(kAXEnabledAttribute, in: item) as? Bool == true else { continue }
                    return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
                }
            }
        }
        return false
    }

    private func value(_ name: String, in element: AXUIElement) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &result) == .success else { return nil }
        return result
    }

    private func children(of element: AXUIElement) -> [AXUIElement] {
        value(kAXChildrenAttribute, in: element) as? [AXUIElement] ?? []
    }
}
