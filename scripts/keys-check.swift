// Verifies that editing shortcuts work inside a KeyPanel hosting a SwiftUI TextField.
// Run: scripts/check.sh (compiled together with Panels.swift and Store.swift).
import AppKit
import SwiftUI

var failures = 0
func expect(_ cond: Bool, _ msg: String) {
    print(cond ? "ok   \(msg)" : "FAIL \(msg)")
    if !cond { failures += 1 }
}

struct Field: View {
    @State var text = "hello world"
    var body: some View { TextField("", text: $text).frame(width: 200).padding() }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.finishLaunching()

let panel = makeFloatingPanel(overFullScreen: false)
let host = FirstMouseHostingView(rootView: Field())
host.frame = NSRect(x: 0, y: 0, width: 240, height: 60)
panel.contentView = host
panel.setFrame(NSRect(x: -2000, y: -2000, width: 240, height: 60), display: true) // off-screen
panel.makeKeyAndOrderFront(nil)

func pump() { RunLoop.main.run(until: Date().addingTimeInterval(0.3)) }
pump()

func findTextField(_ v: NSView) -> NSTextField? {
    if let tf = v as? NSTextField, tf.isEditable { return tf }
    for s in v.subviews { if let f = findTextField(s) { return f } }
    return nil
}

guard let tf = findTextField(host) else { print("FAIL no NSTextField found"); exit(1) }
panel.makeFirstResponder(tf)
pump()
guard let editor = tf.currentEditor() as? NSTextView else { print("FAIL no field editor"); exit(1) }
editor.setSelectedRange(NSRange(location: 0, length: 0))

func key(_ chars: String, _ flags: NSEvent.ModifierFlags, keyCode: UInt16) -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                     windowNumber: panel.windowNumber, context: nil, characters: chars,
                     charactersIgnoringModifiers: chars, isARepeat: false, keyCode: keyCode)!
}

// ⌘A through the real dispatch path
app.sendEvent(key("a", .command, keyCode: 0))
pump()
expect(editor.selectedRange() == NSRange(location: 0, length: (editor.string as NSString).length), "⌘A selects all")

// ⌘Z undoes a typed edit
editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
editor.insertText("!", replacementRange: editor.selectedRange())
pump()
expect(editor.string == "hello world!", "typed text inserted")
app.sendEvent(key("z", .command, keyCode: 6))
pump()
expect(editor.string == "hello world", "⌘Z undoes typing")

// ⌘C / ⌘V / ⌘X: don't touch the user's clipboard; just check they map to an action
// and that the field editor is the target that would handle it.
for (ch, code) in [("c", UInt16(8)), ("v", UInt16(9)), ("x", UInt16(7))] {
    let action = KeyPanel.editingAction(for: key(ch, .command, keyCode: code))
    let target = action.flatMap { NSApp.target(forAction: $0, to: nil, from: panel) } as AnyObject?
    expect(action != nil && target === editor, "⌘\(ch.uppercased()) routes to field editor")
}
expect(KeyPanel.editingAction(for: key("a", [], keyCode: 0)) == nil, "plain 'a' is not intercepted")

print(failures == 0 ? "\nKEYS PASSED" : "\n\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
