import AppKit

/// The same native search field draws the magnifier at both widths.
final class ExpandingSearchItem: NSToolbarItem {
    let searchField = ExpandingSearchField()
    private let glass = NSGlassEffectView()
    private let expandedWidth: CGFloat = 320
    private lazy var width = glass.widthAnchor.constraint(equalToConstant: diameter)
    private var diameter: CGFloat { searchField.intrinsicContentSize.height }
    private(set) var isOpen = false

    var placeholder: String

    init(id: String, title: String, placeholder: String) {
        self.placeholder = placeholder
        super.init(itemIdentifier: .init(id))
        isBordered = false
        autovalidates = false
        label = title
        paletteLabel = label
        searchField.controlSize = .extraLarge
        searchField.setAccessibilityLabel(label)
        Icons.configureSearchField(searchField)
        searchField.onEmptyBlur = { [weak self] in self?.setOpen(false) }
        searchField.onFocus = { [weak self] in self?.setOpen(true) }
        // Lay out the editor at its final width before it receives focus. Reveal
        // it through the glass so neither the text nor the clear button drifts.
        let clip = NSView()
        clip.clipsToBounds = true
        glass.contentView = clip
        glass.cornerRadius = diameter / 2
        searchField.translatesAutoresizingMaskIntoConstraints = false
        clip.addSubview(searchField)
        NSLayoutConstraint.activate([
            width,
            searchField.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            searchField.widthAnchor.constraint(equalToConstant: expandedWidth),
            searchField.topAnchor.constraint(equalTo: clip.topAnchor),
            searchField.bottomAnchor.constraint(equalTo: clip.bottomAnchor)
        ])
        view = glass
    }

    // A search field normally gives its magnifier the placeholder tint even
    // when it is the only visible part of the toolbar item.
    func updateMagnifier(windowIsKey: Bool) {
        let color: NSColor = windowIsKey ? .controlTextColor : .disabledControlTextColor
        guard let symbol = Icons.image(.search).withSymbolConfiguration(.init(paletteColors: [.textColor])) else { return }
        // The search cell applies a translucent symbol palette twice. Draw
        // the opaque symbol at the system control's opacity just once.
        let icon = NSImage(size: symbol.size, flipped: false) { rect in
            let opacity = color.usingColorSpace(.deviceRGB)?.alphaComponent ?? 1
            symbol.draw(in: rect, from: .zero, operation: .sourceOver, fraction: opacity)
            return true
        }
        (searchField.cell as? NSSearchFieldCell)?.searchButtonCell?.image = icon
        searchField.needsDisplay = true
    }

    func beginSearchInteraction() {
        guard isEnabled else { return }
        searchField.window?.makeFirstResponder(searchField)
        searchField.currentEditor()?.selectAll(nil)
    }

    func endSearchInteraction() {
        searchField.stringValue = ""
        setOpen(false)
        if searchField.currentEditor() != nil { searchField.window?.makeFirstResponder(nil) }
    }

    private func setOpen(_ open: Bool) {
        guard isOpen != open else { return }
        isOpen = open
        searchField.placeholderString = open ? placeholder : nil
        let value = open ? expandedWidth : diameter
        guard glass.window?.isVisible == true, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            width.constant = value
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.26
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            width.animator().constant = value
        }
    }
}

final class ExpandingSearchField: NSSearchField {
    fileprivate var onFocus: (() -> Void)?
    fileprivate var onEmptyBlur: (() -> Void)?

    override func textDidEndEditing(_ notification: Notification) {
        super.textDidEndEditing(notification)
        // AppKit can replace the field editor while installing toolbar focus.
        DispatchQueue.main.async { [weak self] in
            guard let self, currentEditor() == nil, stringValue.isEmpty else { return }
            onEmptyBlur?()
        }
    }

    override var searchButtonBounds: NSRect {
        var rect = super.searchButtonBounds
        rect.origin.x = (bounds.height - rect.width) / 2
        return rect
    }

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        onFocus?()
        return true
    }

    override func mouseDown(with event: NSEvent) {
        if isEnabled, currentEditor() == nil, convert(event.locationInWindow, from: nil).x <= bounds.height {
            window?.makeFirstResponder(self)
        } else {
            super.mouseDown(with: event)
        }
    }
}
