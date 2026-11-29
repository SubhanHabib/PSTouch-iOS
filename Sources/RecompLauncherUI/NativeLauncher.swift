import SwiftUI

#if os(iOS)
import UIKit
private typealias NativeHost = UIHostingController<ConsoleLauncher>
#else
import AppKit
private typealias NativeHost = NSHostingController<ConsoleLauncher>
#endif

// The Objective-C++ port uses the same SwiftUI view via this small C ABI.
@MainActor
private func screen(_ model: NSDictionary, _ respond: @escaping (String) -> Void) -> ConsoleLauncher {
    let rows = (model["items"] as? [[String: String]] ?? []).compactMap { row -> LauncherItem? in
        guard let id = row["id"], let title = row["title"] else { return nil }
        return LauncherItem(id, title, detail: row["detail"] ?? "", icon: row["icon"] ?? "opticaldisc",
                            group: row["group"] ?? "Game", playable: row["play"] == "1") { respond(id) }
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
