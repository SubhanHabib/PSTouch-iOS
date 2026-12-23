#if canImport(UIKit)
import UIKit

// The launchers call this before a game starts: it syncs, and when both devices have new saves it asks the
// player which to keep (Siri Remote works on Apple TV) instead of picking for them.
extension PSTouchSaveSync {
    @objc public func prepareAsking(slot: String, directory: URL, completion: @escaping (PSTouchSaveSyncResult) -> Void) {
        prepare(slot: slot, directory: directory) { result in
            guard result.kind == .conflict, let top = Self.topController() else { completion(result); return }
            let when = DateFormatter(); when.dateStyle = .medium; when.timeStyle = .short
            let other = result.otherDevice ?? "another device"
            let alert = UIAlertController(title: "Which saves?",
                message: "This \(Self.deviceName) and \(other) both have new saves since they last synced. The ones you don't pick are kept as a backup.",
                preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "This \(Self.deviceName)" + (result.localDate.map { ", \(when.string(from: $0))" } ?? ""), style: .default) { _ in
                self.resolve(slot: slot, directory: directory, keepThisDevice: true, completion: completion)
            })
            alert.addAction(UIAlertAction(title: other + (result.otherDate.map { ", \(when.string(from: $0))" } ?? ""), style: .default) { _ in
                self.resolve(slot: slot, directory: directory, keepThisDevice: false, completion: completion)
            })
            top.present(alert, animated: true)
        }
    }

    public func prepareAsking(slot: String, directory: URL) async -> PSTouchSaveSyncResult {
        await withCheckedContinuation { done in
            DispatchQueue.main.async { self.prepareAsking(slot: slot, directory: directory) { done.resume(returning: $0) } }
        }
    }

    static func topController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        var top = scenes.flatMap { $0.windows }.first { $0.isKeyWindow }?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }
}
#elseif canImport(AppKit)
import AppKit

// Mac: the same question as an alert, attached to the launcher window when there is one.
extension PSTouchSaveSync {
    @objc public func prepareAsking(slot: String, directory: URL, completion: @escaping (PSTouchSaveSyncResult) -> Void) {
        prepare(slot: slot, directory: directory) { result in
            guard result.kind == .conflict else { completion(result); return }
            let when = DateFormatter(); when.dateStyle = .medium; when.timeStyle = .short
            let other = result.otherDevice ?? "another device"
            let alert = NSAlert()
            alert.messageText = "Which saves?"
            alert.informativeText = "This Mac and \(other) both have new saves since they last synced. The ones you don't pick are kept as a backup."
            alert.addButton(withTitle: "This Mac" + (result.localDate.map { ", \(when.string(from: $0))" } ?? ""))
            alert.addButton(withTitle: other + (result.otherDate.map { ", \(when.string(from: $0))" } ?? ""))
            let picked: (NSApplication.ModalResponse) -> Void = { response in
                self.resolve(slot: slot, directory: directory, keepThisDevice: response == .alertFirstButtonReturn, completion: completion)
            }
            if let window = NSApp.keyWindow ?? NSApp.mainWindow { alert.beginSheetModal(for: window, completionHandler: picked) }
            else { picked(alert.runModal()) }
        }
    }

    public func prepareAsking(slot: String, directory: URL) async -> PSTouchSaveSyncResult {
        await withCheckedContinuation { done in
            DispatchQueue.main.async { self.prepareAsking(slot: slot, directory: directory) { done.resume(returning: $0) } }
        }
    }
}
#endif
