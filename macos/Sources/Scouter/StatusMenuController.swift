import AppKit
import ScouterCore

/// Menu bar icon and menu. No timer: memory is read only in `menuNeedsUpdate`,
/// right before the menu is shown, and nothing runs while it is closed.
final class StatusMenuController: NSObject, NSMenuDelegate {
    private static let iconSymbolName = "memorychip"
    private static let fallbackTitle = "RAM"
    private static let errorText = "Não foi possível ler a memória"
    private static let quitTitle = "Sair do Scouter"
    private static let maxLabelLength = 26
    private static let summaryUsageTabStop: CGFloat = 48
    private static let percentTabStop: CGFloat = 230
    private static let sizeTabStop: CGFloat = 300

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private let rowFont = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)

    override init() {
        super.init()
        configureButton()
        menu.autoenablesItems = false
        menu.delegate = self
        // A status item menu with no items never opens, so the quit item is always there.
        menu.addItem(makeQuitItem())
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        do {
            let snapshot = try SystemMemoryReader.readSnapshot()
            addRows(buildMenuContent(snapshot, appNamesByBundlePath: Self.readRunningAppNamesByBundlePath()))
        } catch {
            menu.addItem(makeRowItem(NSAttributedString(string: Self.errorText)))
        }
        menu.addItem(.separator())
        menu.addItem(makeQuitItem())
    }

    private func configureButton() {
        guard let button = statusItem.button else {
            return
        }
        if let icon = NSImage(systemSymbolName: Self.iconSymbolName, accessibilityDescription: "Scouter") {
            icon.isTemplate = true
            button.image = icon
        } else {
            button.title = Self.fallbackTitle
        }
    }

    private static func readRunningAppNamesByBundlePath() -> [String: String] {
        var appNamesByBundlePath: [String: String] = [:]
        for application in NSWorkspace.shared.runningApplications {
            guard let bundlePath = application.bundleURL?.path, let name = application.localizedName else {
                continue
            }
            appNamesByBundlePath[bundlePath] = appNamesByBundlePath[bundlePath] ?? name
        }
        return appNamesByBundlePath
    }

    private func addRows(_ content: MenuContent) {
        for row in content.summaryRows {
            menu.addItem(makeRowItem(summaryTitle(row)))
        }
        menu.addItem(.separator())
        for row in content.usageRows {
            menu.addItem(makeRowItem(usageTitle(row)))
        }
    }

    private func summaryTitle(_ row: SummaryRow) -> NSAttributedString {
        let title = NSMutableAttributedString(
            string: row.title,
            attributes: [.font: NSFontManager.shared.convert(rowFont, toHaveTrait: .boldFontMask)])
        title.append(NSAttributedString(string: "\t\(row.usage)\t\(row.percent)", attributes: [.font: rowFont]))
        title.addAttribute(
            .paragraphStyle,
            value: paragraphStyle(tabStops: [
                NSTextTab(textAlignment: .left, location: Self.summaryUsageTabStop),
                NSTextTab(textAlignment: .right, location: Self.sizeTabStop),
            ]),
            range: NSRange(location: 0, length: title.length))
        return title
    }

    private func usageTitle(_ row: UsageRow) -> NSAttributedString {
        let font = row.isOthers ? NSFontManager.shared.convert(rowFont, toHaveTrait: .italicFontMask) : rowFont
        return NSAttributedString(
            string: "\(truncated(row.label))\t\(row.percent)\t\(row.size)",
            attributes: [
                .font: font,
                .paragraphStyle: paragraphStyle(tabStops: [
                    NSTextTab(textAlignment: .right, location: Self.percentTabStop),
                    NSTextTab(textAlignment: .right, location: Self.sizeTabStop),
                ]),
            ])
    }

    private func paragraphStyle(tabStops: [NSTextTab]) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.tabStops = tabStops
        return style
    }

    private func truncated(_ label: String) -> String {
        label.count > Self.maxLabelLength ? "\(label.prefix(Self.maxLabelLength - 1))…" : label
    }

    /// Data rows have no action: clicking one only closes the menu.
    private func makeRowItem(_ title: NSAttributedString) -> NSMenuItem {
        let item = NSMenuItem(title: title.string, action: nil, keyEquivalent: "")
        item.attributedTitle = title
        return item
    }

    private func makeQuitItem() -> NSMenuItem {
        NSMenuItem(title: Self.quitTitle, action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }
}
