import Foundation
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

// The launcher's "Sync saves" setting. Every app shows the same row: PSTouchSavesUI's LauncherItem.syncSavesFolder
// for the Swift launchers, these two members for the Objective-C one (PS3).
extension PSTouchSaveSync {
    /// Where saves go, for the row's detail: "iCloud", a folder's name, both, or "Off".
    @objc public var settingDetail: String {
        switch (cloudAvailable, folderName) {
        case (true, let folder?): return "iCloud and \(folder)"
        case (true, nil): return "iCloud"
        case (false, let folder?): return folder
        default: return "Off"
        }
    }

    /// Can this device pick a folder? Apple TV has no Files app.
    @objc public var canChooseFolder: Bool {
        #if os(iOS) || os(macOS)
        return true
        #else
        return false
        #endif
    }

    /// The row's tap. With no folder yet it opens the folder picker; with one it offers another folder or stopping.
    /// `completion(true)` when the setting changed.
    @objc public func chooseFolder(completion: @escaping (Bool) -> Void) {
        DispatchQueue.main.async { self.chooseFolderOnMain(completion) }
    }

    private func explain(_ folder: String) -> String {
        "Saves sync with “\(folder)”. Choose the same folder on your other devices to carry on there."
    }

    #if os(iOS)
    private func chooseFolderOnMain(_ completion: @escaping (Bool) -> Void) {
        guard let top = Self.topController() else { completion(false); return }
        guard let folder = folderName else { PSTouchSaveFolderPicker.present(from: top, completion: completion); return }
        let alert = UIAlertController(title: "Sync saves", message: explain(folder), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Choose another folder", style: .default) { _ in
            PSTouchSaveFolderPicker.present(from: top, completion: completion)
        })
        alert.addAction(UIAlertAction(title: "Stop syncing", style: .destructive) { _ in self.forgetFolder(); completion(true) })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completion(false) })
        top.present(alert, animated: true)
    }
    #elseif os(macOS)
    private func chooseFolderOnMain(_ completion: @escaping (Bool) -> Void) {
        if let folder = folderName {
            let alert = NSAlert()
            alert.messageText = "Sync saves"
            alert.informativeText = explain(folder)
            alert.addButton(withTitle: "Choose Another Folder…")
            alert.addButton(withTitle: "Stop Syncing")
            alert.addButton(withTitle: "Cancel")
            switch alert.runModal() {
            case .alertFirstButtonReturn: break
            case .alertSecondButtonReturn: forgetFolder(); completion(true); return
            default: completion(false); return
            }
        }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.canCreateDirectories = true
        panel.prompt = "Sync Saves Here"
        panel.message = "Choose a folder for your saves, such as one in iCloud Drive. Choose the same folder on your other devices."
        let drive = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
        if FileManager.default.fileExists(atPath: drive.path) { panel.directoryURL = drive }
        guard panel.runModal() == .OK, let url = panel.url else { completion(false); return }
        completion((try? useFolder(url)) != nil)
    }
    #else
    private func chooseFolderOnMain(_ completion: @escaping (Bool) -> Void) { completion(false) }
    #endif
}
