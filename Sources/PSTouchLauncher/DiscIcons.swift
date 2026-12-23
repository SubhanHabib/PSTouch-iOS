import CoreGraphics
import Foundation

/// The disc pictures the menus on screen are using. The launcher asks for one per row that has a `disc`,
/// and redraws when it is ready. Each disc is read once while the app runs.
@MainActor final class DiscIcons: ObservableObject {
    static let shared = DiscIcons()
    @Published private var images: [String: CGImage] = [:]
    private var asked = Set<String>()

    /// Nil until the picture is ready, and for a disc that has none.
    func icon(_ generation: ConsoleGeneration, id: String, disc: URL) -> CGImage? {
        let key = "\(generation.rawValue) \(id)"
        if asked.insert(key).inserted {
            Task { if let image = await DiscArt.icon(generation, id: id, disc: disc) { images[key] = image } }
        }
        return images[key]
    }
}
