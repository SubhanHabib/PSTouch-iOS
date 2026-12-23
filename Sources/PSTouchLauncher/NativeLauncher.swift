import SwiftUI

#if canImport(UIKit)
import UIKit
private typealias NativeHost = UIHostingController<ConsoleLauncher>
#else
import AppKit
private typealias NativeHost = NSHostingController<ConsoleLauncher>
#endif

// The Objective-C++ port uses the same SwiftUI view via this small C ABI.
@MainActor
private func screen(_ model: NSDictionary, _ respond: @escaping (String) -> Void) -> ConsoleLauncher {
    // Rows may carry a choice list (GameSettings rows): values, value. A pick
    // comes back as "id=index", which -[RGPGameSettings handleAction:...] reads.
    let rows = (model["items"] as? [[String: Any]] ?? []).compactMap { row -> LauncherItem? in
        guard let id = row["id"] as? String, let title = row["title"] as? String else { return nil }
        let detail = row["detail"] as? String ?? "", group = row["group"] as? String ?? "Game"
        let play = (row["play"] as? String) == "1" || (row["play"] as? Bool) == true
        if let values = row["values"] as? [String], !values.isEmpty {
            return LauncherItem(id, title, detail: detail, icon: row["icon"] as? String ?? "slider.horizontal.3",
                                group: group, playable: play, choices: values,
                                chosen: (row["value"] as? NSNumber)?.intValue ?? -1,
                                choose: { respond("\(id)=\($0)") }) { respond(id) }
        }
        // "enabled": false is an information row (Storage "Free space"): shown, not tappable.
        let enabled = (row["enabled"] as? NSNumber)?.boolValue ?? true
        var item = LauncherItem(id, title, detail: detail, icon: row["icon"] as? String ?? "opticaldisc",
                                group: group, playable: play, action: enabled ? { respond(id) } : nil)
        // "disc": the game's image file or folder. The menu shows the picture on it.
        if let disc = row["disc"] as? String { item.disc = URL(fileURLWithPath: disc) }
        // "artwork": the CGImage RGPDiscArt handed over.
        if let art = row["artwork"], CFGetTypeID(art as CFTypeRef) == CGImage.typeID { item.artwork = (art as! CGImage) }
        return item
    }
    return ConsoleLauncher(.ps3, title: model["title"] as? String ?? "", items: rows,
                           message: model["message"] as? String ?? "", progress: model["progress"] as? Double,
                           busy: model["busy"] as? Bool ?? false, menu: model["menu"] as? Bool ?? false)
}

public typealias LauncherCallback = @convention(block) (NSString) -> Void
@MainActor @_cdecl("RGPCreateLauncher")
public func createLauncher(_ model: NSDictionary, _ action: @escaping LauncherCallback) -> UnsafeMutableRawPointer {
    let host = NativeHost(rootView: screen(model) { action($0 as NSString) })
    return Unmanaged.passRetained(host).toOpaque()
}

@MainActor @_cdecl("RGPUpdateLauncher")
public func updateLauncher(_ pointer: UnsafeMutableRawPointer, _ model: NSDictionary, _ action: @escaping LauncherCallback) {
    let host = Unmanaged<NativeHost>.fromOpaque(pointer).takeUnretainedValue()
    host.rootView = screen(model) { action($0 as NSString) }
}

public typealias DiscArtCallback = @convention(block) (CGImage?) -> Void
/// The picture on the player's own disc, in this console's menu style. Calls back on the main thread;
/// nil when the disc holds none. `console` is 1, 2 or 3.
@MainActor @_cdecl("RGPDiscArt")
public func discArt(_ console: Int, _ id: NSString, _ disc: NSString, _ done: @escaping DiscArtCallback) {
    guard let generation = ConsoleGeneration(rawValue: console) else { return done(nil) }
    let id = id as String, disc = URL(fileURLWithPath: disc as String)
    Task { @MainActor in done(await DiscArt.icon(generation, id: id, disc: disc)) }
}
