import AppKit
import XCTest
@testable import McDiff
@testable import McDiffCore

final class HomeLayoutTests: XCTestCase {
    @MainActor
    func testSearchExpandsInPlaceAndClosesOnEscapeOrEmptyBlur() async throws {
        _ = NSApplication.shared
        let controller = ReviewWindowController(github: testGitHubClient())
        let window = try XCTUnwrap(controller.window)
        defer { window.delegate = nil; controller.close() }
        let chrome = try XCTUnwrap(window.contentView?.superview)
        controller.home.setUnavailable(nil)
        let item = controller.home.searchItem
        let toolbar = try XCTUnwrap(window.toolbar)
        let position = try XCTUnwrap(toolbar.items.firstIndex { $0 === item })
        XCTAssertEqual(toolbar.items[position - 1].itemIdentifier, .space)
        XCTAssertEqual(toolbar.items[position - 2].itemIdentifier.rawValue, "refresh")
        let field = item.searchField
        let glass = try XCTUnwrap(item.view)
        for width in [1080, 1440] {
            window.setContentSize(NSSize(width: width, height: 720))
            chrome.layoutSubtreeIfNeeded()
            let resting = glass.convert(glass.bounds, to: chrome)
            let magnifier = field.convert(field.searchButtonBounds, to: chrome)
            XCTAssertEqual(magnifier.midX, resting.midX, accuracy: 1)
            XCTAssertEqual(resting.width, resting.height, accuracy: 1)
            if width == 1080 {
                XCTAssertTrue(window.makeFirstResponder(field))
            } else {
                controller.perform(NSSelectorFromString("findInReview"))
            }
            for _ in 0..<50 where glass.frame.width != 320 {
                try await Task.sleep(for: .milliseconds(10))
            }
            chrome.layoutSubtreeIfNeeded()
            let opened = glass.convert(glass.bounds, to: chrome)
            XCTAssertEqual(field.convert(field.searchButtonBounds, to: chrome).midX, magnifier.midX, accuracy: 1)
            XCTAssertEqual(opened.minX, resting.minX, accuracy: 1)
            XCTAssertTrue(item.isOpen)
            let textView = try XCTUnwrap(field.currentEditor() as? NSTextView)
            let editorFrame = textView.convert(textView.bounds, to: field)
            XCTAssertLessThanOrEqual(editorFrame.maxX, field.cancelButtonBounds.minX + 1)
            XCTAssertGreaterThanOrEqual(editorFrame.minX, field.searchButtonBounds.maxX)
            XCTAssertGreaterThan(editorFrame.width, 240)
            XCTAssertEqual(glass.frame.width, 320, accuracy: 1)
            XCTAssertTrue(toolbar.items[position] === item)
            XCTAssertTrue(toolbar.visibleItems?.contains { $0.itemIdentifier.rawValue == "refresh" } == true)
            if width == 1080 {
                field.stringValue = "example"
                XCTAssertTrue(controller.home.control(field, textView: textView,
                                                       doCommandBy: #selector(NSResponder.cancelOperation(_:))))
            } else {
                window.makeFirstResponder(controller.home.table)
            }
            for _ in 0..<50 where glass.frame.width != resting.width {
                try await Task.sleep(for: .milliseconds(10))
            }
            XCTAssertFalse(item.isOpen)
            XCTAssertEqual(field.stringValue, "")
            chrome.layoutSubtreeIfNeeded()
            XCTAssertEqual(glass.frame.width, resting.width, accuracy: 1)
            XCTAssertFalse(window.isVisible)
        }
    }

    @MainActor
    func testListFillsHomeThroughResumeRemovalAndHiddenResize() async throws {
        _ = NSApplication.shared
        let rows = try (1...100).map {
            PRSummary(pr: try GitHubPR.parse("https://github.com/org/repo/pull/\($0)"),
                      title: "Pull request \($0)", createdAt: Date(), isDraft: false)
        }
        let home = PRHomeController { _, page in
            let start = (page - 1) * PRPage.pageSize
            return PRPage(items: Array(rows[start..<min(rows.count, start + PRPage.pageSize)]),
                          totalCount: rows.count)
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 800),
                              styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.toolbar = NSToolbar(identifier: "home-layout-test")
        window.toolbarStyle = .unified
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 1100, height: 800))
        window.contentView = root
        home.view.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(home.view)
        NSLayoutConstraint.activate([
            home.view.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            home.view.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            home.view.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor),
            home.view.bottomAnchor.constraint(equalTo: root.bottomAnchor)
        ])
        home.refresh()
        for _ in 0..<400 {
            if !home.isLoading { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(home.table.numberOfRows, 100)

        func assertListFillsHome(file: StaticString = #filePath, line: UInt = #line) {
            root.layoutSubtreeIfNeeded()
            let scrollFrame = home.view.convert(home.scroll.bounds, from: home.scroll)
            XCTAssertGreaterThan(home.scroll.frame.height, home.view.bounds.height - 100, file: file, line: line)
            XCTAssertEqual(home.view.bounds.maxY - scrollFrame.maxY, 6, accuracy: 1, file: file, line: line)
            XCTAssertGreaterThan(home.scroll.contentView.bounds.height, home.view.bounds.height - 120, file: file, line: line)
            XCTAssertLessThanOrEqual(home.view.frame.maxY, root.bounds.maxY - root.safeAreaInsets.top,
                                     file: file, line: line)
        }

        assertListFillsHome()
        XCTAssertTrue(home.table.visibleRect.contains(home.table.rect(ofRow: 0)))
        home.resumeTitle = "Current review"
        assertListFillsHome()
        home.scroll.contentView.scroll(to: NSPoint(x: 0, y: 300))
        home.scroll.reflectScrolledClipView(home.scroll.contentView)
        let origin = home.scroll.contentView.bounds.origin
        home.view.isHidden = true
        window.setContentSize(NSSize(width: 1200, height: 950))
        home.resumeTitle = nil
        home.view.isHidden = false
        assertListFillsHome()
        XCTAssertEqual(home.scroll.contentView.bounds.origin, origin)
        XCTAssertEqual(home.table.numberOfRows, 100)
        for _ in 0..<3 {
            home.resumeTitle = "Another review"
            assertListFillsHome()
            home.resumeTitle = nil
            assertListFillsHome()
            XCTAssertEqual(home.scroll.contentView.bounds.origin, origin)
        }
        home.setUnavailable(.signedOut)
        assertListFillsHome()
        XCTAssertEqual(home.table.numberOfRows, 0)
        XCTAssertFalse(window.isVisible)
    }
}
