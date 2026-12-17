import AppKit
import BetterExplorerCore

/// Installs the app a disk image brings (FE-171): asks, copies it to Applications, ejects the image. Finder isn't involved.
/// macOS marks files copied from a downloaded image as downloaded, so it still checks the app when it first opens.
enum AppInstall {
    /// What the prompt needs from the disk, read off the main thread.
    struct Offer {
        let installer: AppInstaller
        /// Applications/<the app>, whether or not it is there yet.
        let target: URL
        let version: String?
        let isInstalled: Bool
        let installedVersion: String?

        init?(volume: URL) {
            guard let installer = AppInstaller.find(in: volume) else { return nil }
            self.installer = installer
            target = AppInstall.applicationsFolder.appendingPathComponent(installer.app.lastPathComponent)
            version = AppInstaller.version(of: installer.app)
            isInstalled = FileOps.exists(target)
            installedVersion = isInstalled ? AppInstaller.version(of: target) : nil
        }
    }

    /// Scripted runs never touch the real Applications folder (`BETTER_EXPLORER_TEST_APPLICATIONS` names theirs).
    private static var applicationsFolder: URL {
        if AppDelegate.isHeadless {
            return Automation.environment["BETTER_EXPLORER_TEST_APPLICATIONS"].map { URL(fileURLWithPath: $0, isDirectory: true) }
                ?? TemporaryFiles.headlessFolder("Applications")
        }
        return AppInstaller.applicationsFolder()
    }

    static func ask(_ offer: Offer, in controller: BrowserWindowController?, showFiles: @escaping () -> Void) {
        let alert = NSAlert()
        alert.icon = NSWorkspace.shared.icon(forFile: offer.installer.app.path)
        alert.messageText = offer.isInstalled ? L10n.format("Replace “%@”?", offer.installer.name) : L10n.format("Install “%@”?", offer.installer.name)
        alert.informativeText = explanation(offer)
        alert.addButton(withTitle: offer.isInstalled ? L10n.tr("Replace") : L10n.tr("Install"))
        alert.addButton(withTitle: L10n.tr("Show Files"))
        alert.addButton(withTitle: L10n.tr("Cancel"))
        AlertSheets.present(alert, in: controller?.window) { [weak controller] response in
            switch response {
            case .alertFirstButtonReturn: install(offer, in: controller)
            case .alertSecondButtonReturn: showFiles()
            default: break
            }
        }
    }

    private static func explanation(_ offer: Offer) -> String {
        guard offer.isInstalled else {
            return offer.version.map { L10n.format("Better Explorer copies version %@ to your Applications folder.", $0) }
                ?? L10n.tr("Better Explorer copies it to your Applications folder.")
        }
        guard let old = offer.installedVersion, let new = offer.version else {
            return L10n.tr("It is already in your Applications folder. The installed copy goes to the Trash.")
        }
        return L10n.format("Version %@ is in your Applications folder, and this disk image has version %@. The installed copy goes to the Trash.",
                           "\(old)", "\(new)")
    }

    private static func install(_ offer: Offer, in controller: BrowserWindowController?) {
        let target = offer.target
        // Replacing an app that is open would pull its files away while it runs.
        guard !NSWorkspace.shared.runningApplications.contains(where: { $0.bundleURL?.standardizedFileURL.path == target.standardizedFileURL.path }) else {
            return ArchiveFeature.alert(L10n.format("“%@” is open.", offer.installer.name),
                                        L10n.tr("Quit it, then open the disk image again to install the new version."), in: controller?.window)
        }
        let folder = target.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            return ArchiveFeature.alert(L10n.format("“%@” couldn't be installed.", offer.installer.name), error.localizedDescription, in: controller?.window)
        }
        OperationCenter.shared.start(.copy, sources: [offer.installer.app], destination: folder, window: controller?.window,
                                     replacesExisting: offer.isInstalled) { [weak controller] report in
            // Problems were shown by the job; a cancelled one leaves the image mounted to try again.
            guard let installed = report.committed.first?.destination else { return }
            finish(offer, installed: installed, in: controller)
        }
    }

    private static func finish(_ offer: Offer, installed: URL, in controller: BrowserWindowController?) {
        DispatchQueue.global(qos: .userInitiated).async {
            let ejected = (try? SystemOpen.eject(offer.installer.volume)) != nil
            DispatchQueue.main.async {
                let alert = NSAlert()
                alert.icon = NSWorkspace.shared.icon(forFile: installed.path)
                alert.messageText = L10n.format("“%@” is installed.", offer.installer.name)
                alert.informativeText = ejected ? L10n.tr("It is in your Applications folder, and the disk image was ejected.")
                    : L10n.tr("It is in your Applications folder. The disk image is still in use, so it wasn't ejected.")
                alert.addButton(withTitle: L10n.tr("Open"))
                alert.addButton(withTitle: L10n.tr("Done"))
                AlertSheets.present(alert, in: controller?.window) { response in
                    if response == .alertFirstButtonReturn { SystemOpen.openApplication(at: installed) }
                }
            }
        }
    }
}
