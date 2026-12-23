#if os(macOS)
import AppKit

/// Makes the shortcuts of the menu bar work, and leaves a text field its own keys.
enum MenuKeys {
    static func watch() {
        _ = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let isSpace = event.characters == " "
            guard isSpace || event.modifierFlags.contains(.command) else { return event }
            let responder = event.window?.firstResponder

            // Command and an arrow move the cursor in a text field. A menu that has the same keys gets them first.
            if [.leftArrow, .rightArrow].contains(event.specialKey),
               let editor = responder as? NSTextView, editor.isEditable {
                editor.keyDown(with: event)
                return nil
            }

            // SwiftUI brings a menu up to date when it opens. An item that was not available when the app started would
            // stay so until then, and its shortcut would do nothing (macOS 26.6).
            for menu in NSApp.mainMenu?.items.compactMap(\.submenu) ?? [] {
                menu.delegate?.menuNeedsUpdate?(menu)
            }

            // A key without Command goes to a menu last. The sidebar would keep a space to look for a name.
            if isSpace, responder is NSTableView, NSApp.mainMenu?.performKeyEquivalent(with: event) == true {
                return nil
            }
            return event
        }
    }
}
#endif
