import AppKit
import SwiftUI

/// A plain single-line text field that reports the arrow keys, Return and Esc, which SwiftUI's
/// `TextField` cannot intercept on macOS 13, so a suggestion list can be driven from the keyboard.
struct SuggestingTextField: NSViewRepresentable {
    enum Command { case up, down, submit, cancel }

    let placeholder: String
    @Binding var text: String
    @Binding var isFocused: Bool
    var font: NSFont = .systemFont(ofSize: 20, weight: .semibold)
    /// Returns whether the command was handled; unhandled commands get the field's default behavior.
    var onCommand: (Command) -> Bool

    func makeNSView(context: Context) -> FocusableTextField {
        let field = FocusableTextField()
        field.delegate = context.coordinator
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.lineBreakMode = .byTruncatingTail
        field.cell?.usesSingleLineMode = true
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: FocusableTextField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
        field.placeholderString = placeholder
        field.font = font
        field.wantsFocus = isFocused
        if isFocused, !field.isEditing { field.focusWhenPossible() }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: SuggestingTextField

        init(parent: SuggestingTextField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func controlTextDidBeginEditing(_ notification: Notification) {
            if !parent.isFocused { parent.isFocused = true }
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            if parent.isFocused { parent.isFocused = false }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveUp(_:)): return parent.onCommand(.up)
            case #selector(NSResponder.moveDown(_:)): return parent.onCommand(.down)
            case #selector(NSResponder.insertNewline(_:)): return parent.onCommand(.submit)
            case #selector(NSResponder.cancelOperation(_:)): return parent.onCommand(.cancel)
            default: return false
            }
        }
    }
}

final class FocusableTextField: NSTextField {
    var wantsFocus = false

    var isEditing: Bool {
        guard let editor = currentEditor() else { return false }
        return window?.firstResponder === editor
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if wantsFocus { focusWhenPossible() }
    }

    /// Defers to the next run loop pass: becoming first responder during a SwiftUI update is unreliable.
    func focusWhenPossible() {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.wantsFocus, !self.isEditing, let window = self.window else { return }
            window.makeFirstResponder(self)
        }
    }
}
