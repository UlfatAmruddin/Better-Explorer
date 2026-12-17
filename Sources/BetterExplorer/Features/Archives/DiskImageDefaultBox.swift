import AppKit
import BetterExplorerCore
import UniformTypeIdentifiers

/// "Open disk images with Better Explorer" on Folder Options' General page: the choice lives in macOS, so it applies
/// at once and shows what macOS says.
final class DiskImageDefaultBox: NSButton {
    static let identifier = NSUserInterfaceItemIdentifier("archives.default-disk-images")
    private static let types = DiskImage.contentTypes.compactMap { UTType($0) }

    static func group() -> NSView {
        let group = GroupBoxView(title: L10n.tr("Disk images"), symbol: "opticaldiscdrive")
        group.content.addArrangedSubview(DiskImageDefaultBox())
        group.content.addArrangedSubview(DialogStyle.note(L10n.tr("Downloaded apps then install without Finder. It applies at once.")))
        return group
    }

    private init() {
        super.init(frame: .zero)
        setButtonType(.switch)
        title = L10n.tr("Open .dmg files from browsers and other apps here")
        font = DialogStyle.font
        identifier = Self.identifier
        target = self
        action = #selector(toggled)
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    /// macOS may have been told otherwise since the dialog was last open.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self)
        guard let window else { return }
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: NSWindow.didBecomeKeyNotification, object: window)
    }

    @objc private func refresh() {
        state = Self.types.first.map(SystemOpen.isDefaultApplication) == true ? .on : .off
    }

    @objc private func toggled() {
        let app = state == .on ? Bundle.main.bundleURL : SystemOpen.diskImageMounter
        let group = DispatchGroup()
        var failure: Error?
        for type in Self.types {
            group.enter()
            SystemOpen.setDefaultApplication(at: app, toOpen: type) { error in
                DispatchQueue.main.async {
                    failure = failure ?? error
                    group.leave()
                }
            }
        }
        group.notify(queue: .main) { [weak self] in
            if !SystemOpen.isSuppressed { self?.refresh() }
            if let failure { ArchiveFeature.alert(L10n.tr("macOS didn't change the default app."), failure.localizedDescription, in: self?.window) }
        }
    }
}
