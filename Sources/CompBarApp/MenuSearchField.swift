import AppKit
import SwiftUI

@MainActor
struct MenuSearchField: NSViewRepresentable {
    let model: PrototypeModel
    private let query: String
    private let focusRequest: Int
    private let isActive: Bool

    init(model: PrototypeModel) {
        self.model = model
        query = model.searchQuery
        focusRequest = model.searchFocusRequest
        isActive = !model.isShowingSystemItems
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model)
    }

    func makeNSView(context: Context) -> SearchField {
        let field = SearchField()
        field.placeholderString = "Поиск меню приложений"
        field.setAccessibilityLabel("Поиск меню приложений")
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.syncQuery(_:))
        return field
    }

    func updateNSView(_ field: SearchField, context: Context) {
        let isComposing = (field.currentEditor() as? NSTextView)?.hasMarkedText() == true
        if !isComposing, field.stringValue != query { field.stringValue = query }
        field.updateFocus(request: focusRequest, active: isActive)
    }

    final class SearchField: NSSearchField {
        private var focusRequest: Int?
        private var needsFocus = false

        func updateFocus(request: Int, active: Bool) {
            guard active else {
                focusRequest = nil
                needsFocus = false
                return
            }
            guard focusRequest != request else { return }
            focusRequest = request
            needsFocus = true
            focusWhenReady()
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if let window {
                NotificationCenter.default.removeObserver(self, name: NSWindow.didBecomeKeyNotification, object: window)
            }
            super.viewWillMove(toWindow: newWindow)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window {
                NotificationCenter.default.addObserver(
                    self, selector: #selector(windowDidBecomeKey(_:)), name: NSWindow.didBecomeKeyNotification, object: window
                )
            }
            focusWhenReady()
        }

        @objc private func windowDidBecomeKey(_ notification: Notification) {
            focusWhenReady()
        }

        private func focusWhenReady() {
            guard needsFocus, window != nil else { return }
            // Wait until SwiftUI has attached the active tab and AppKit can edit the field.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.needsFocus, let window = self.window,
                      window.isKeyWindow, !self.isHiddenOrHasHiddenAncestor else { return }
                if window.makeFirstResponder(self) { self.needsFocus = false }
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSSearchFieldDelegate {
        let model: PrototypeModel

        init(model: PrototypeModel) {
            self.model = model
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSSearchField else { return }
            syncQuery(field)
        }

        @objc func syncQuery(_ field: NSSearchField) {
            if model.searchQuery != field.stringValue { model.searchQuery = field.stringValue }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            guard !textView.hasMarkedText() else { return false }
            switch command {
            case #selector(NSResponder.moveDown(_:)):
                model.moveSearchSelection(by: 1)
            case #selector(NSResponder.moveUp(_:)):
                model.moveSearchSelection(by: -1)
            case #selector(NSResponder.insertNewline(_:)):
                if model.searchQuery != textView.string { model.searchQuery = textView.string }
                model.openSelectedSearchMenu()
            default:
                return false
            }
            return true
        }
    }
}
