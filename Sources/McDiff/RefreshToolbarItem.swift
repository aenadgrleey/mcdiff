import AppKit

/// Animate only the template image so AppKit keeps drawing the native toolbar button.
final class RefreshToolbarItem: NSToolbarItem {
    private var animation: Task<Void, Never>?
    private var keepSpinning = false

    init() {
        super.init(itemIdentifier: .init("refresh"))
        image = Icons.image(.refresh)
        isBordered = true
        autovalidates = false
    }

    deinit { animation?.cancel() }

    func update(home: Bool, loading: Bool, enabled: Bool) {
        let title = home ? "Refresh pull requests" : "Refresh comparison"
        let help = loading ? (home ? "Updating pull requests…" : "Updating comparison…") : "\(title) (⌘R)"
        if label != title { label = title; paletteLabel = title }
        if toolTip != help { toolTip = help }
        isEnabled = enabled && !loading
        keepSpinning = loading && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard keepSpinning, animation == nil else { return }
        animation = Task { [weak self] in
            var frame = 0
            // Finish at twelve o'clock. A new request can continue the same turn.
            while !Task.isCancelled, self != nil {
                if frame == 0 && self?.keepSpinning != true {
                    self?.animation = nil
                    return
                }
                frame = (frame + 1) % Self.frames.count
                self?.image = Self.frames[frame]
                try? await Task.sleep(for: .milliseconds(30))
            }
        }
    }

    private static let frames: [NSImage] = [Icons.image(.refresh)] + (1..<30).map { step in
        let arrow = Icons.image(.refresh)
        let size = arrow.size
        let frame = NSImage(size: size, flipped: false) { rect in
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            let transform = NSAffineTransform()
            transform.translateX(by: rect.midX, yBy: rect.midY)
            transform.rotate(byDegrees: -12 * CGFloat(step))
            transform.translateX(by: -rect.midX, yBy: -rect.midY)
            transform.concat()
            arrow.draw(in: rect)
            return true
        }
        frame.isTemplate = true
        return frame
    }
}
