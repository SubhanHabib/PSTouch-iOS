import SwiftUI
import GameController

public enum ConsoleGeneration: Int {
    case ps1 = 1, ps2, ps3

}

public struct LauncherItem: Identifiable {
    public let id: String
    let title: String
    let detail: String
    let icon: String
    let group: String
    let playable: Bool
    let action: (() -> Void)?
    // A setting row: the labels a list can offer, the one in use, and the pick.
    // A tap still runs `action` (the next value); dashboards with a list use `choose`.
    let choices: [String]
    let chosen: Int
    let choose: ((Int) -> Void)?

    public init(_ id: String, _ title: String, detail: String = "", icon: String = "opticaldisc",
                group: String = "Game", playable: Bool = false, action: (() -> Void)? = nil) {
        self.init(id, title, detail: detail, icon: icon, group: group, playable: playable,
                  choices: [], chosen: -1, choose: nil, action: action)
    }

    /// A setting row. `action` moves to the next choice; `choose` picks one by index.
    public init(_ id: String, _ title: String, detail: String = "", icon: String = "slider.horizontal.3",
                group: String, playable: Bool = false, choices: [String], chosen: Int,
                choose: ((Int) -> Void)?, action: (() -> Void)?) {
        self.id = id
        self.title = title
        self.detail = detail
        self.icon = icon
        self.group = group
        self.playable = playable
        self.action = action
        self.choices = choices
        self.chosen = chosen
        self.choose = choose
    }

    /// The pause menu's first row, the same in every app.
    public static func returnToGame(_ action: @escaping () -> Void) -> LauncherItem {
        LauncherItem("resume", "Return to game", icon: "play.fill", action: action)
    }

    /// Leaves the game for the library. Put it last: the overlays keep the host's order.
    public static func quitGame(detail: String = "Back to the library", _ action: @escaping () -> Void) -> LauncherItem {
        LauncherItem("quit", "Quit game", detail: detail, icon: "xmark.circle", action: action)
    }
}

public struct ConsoleLauncher: View {
    let generation: ConsoleGeneration
    let items: [LauncherItem]
    let title: String
    let message: String
    let progress: Double?
    let busy: Bool
    let menu: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var category = "Game"
    @State private var focused: String?
    @State private var opening: String?
    @State private var booting = false
    @State private var previousInput = 0
    @State private var pending: Task<Void, Never>?
    private static var booted = Set<Int>()

    public init(_ generation: ConsoleGeneration, title: String = "", items: [LauncherItem],
                message: String = "", progress: Double? = nil, busy: Bool = false, menu: Bool = false) {
        self.generation = generation
        self.title = title
        self.items = items
        self.message = message
        self.progress = progress
        self.busy = busy
        self.menu = menu
    }

    private var groups: [String] { items.reduce(into: []) { if !$0.contains($1.group) { $0.append($1.group) } } }
    private var current: String { groups.contains(category) ? category : groups.first ?? "Game" }
    private var visible: [LauncherItem] { items.filter { $0.group == current } }
    private var selected: String? {
        visible.contains(where: { $0.id == focused }) ? focused : visible.first(where: { $0.action != nil })?.id
    }

    public var body: some View {
        #if os(tvOS)
        nativeScreen  // tvOS has no WebKit, so every console uses the native screen.
        #else
        if generation == .ps1 { nativeScreen }
        // The page fills the screen, under the camera and home bar too; its CSS keeps
        // the content inside env(safe-area-inset-*), so no black strips are left.
        else { WebDashboard(screen: self).ignoresSafeArea().background(Color.black.ignoresSafeArea()) }
        #endif
    }

    private var ps1Tint: Color { Color(red: 0.10, green: 0.17, blue: 0.32) }

    private var nativeScreen: some View {
        GeometryReader { geo in
            let wide = geo.size.width > 620
            ZStack {
                ConsoleBackdrop()
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("PlayStation")
                            .font(.system(size: wide ? 31 : 25, weight: .bold))
                            .tracking(-1)
                        Spacer()
                        Image(systemName: menu ? "pause.circle" : "opticaldisc")
                            .font(.title2).accessibilityHidden(true)
                    }
                    if !title.isEmpty { Text(title).font(.headline) }
                    if groups.count > 1 {
                        // Narrow screens (a folded phone) drop the icons, then scroll,
                        // so a label never breaks mid-word.
                        ViewThatFits(in: .horizontal) {
                            categoryTabs(icons: true)
                            categoryTabs(icons: false)
                            ScrollView(.horizontal, showsIndicators: false) { categoryTabs(icons: false).padding(.trailing, 3) }
                        }
                    }
                    ScrollViewReader { reader in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(visible) { item in
                                    row(item).id(item.id)
                                }
                            }.padding(3).padding(.vertical, 5)
                        }.onChange(of: focused) { id in if let id { reader.scrollTo(id) } }
                    }
                    if let progress { ProgressView(value: progress).tint(ps1Tint) }
                    if !message.isEmpty {
                        ScrollView { Text(message).font(.footnote).frame(maxWidth: .infinity, alignment: .leading) }
                            .frame(maxHeight: 52)
                    }
                }
                .padding(.horizontal, wide ? 55 : 23).padding(.vertical, geo.size.height < 400 ? 10 : 24)
                .frame(maxWidth: 850)
                .disabled(busy || opening != nil || booting)
                .accessibilityHidden(booting || opening != nil)
                if booting || opening != nil {
                    VStack(spacing: 18) {
                        Image(systemName: opening == nil ? "diamond.fill" : "opticaldisc")
                            .font(.system(size: 44, weight: .light))
                        Text(opening ?? "PlayStation").font(.title2)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background { ConsoleBackdrop() }
                }
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.black)
        .environment(\.colorScheme, .light)
        .onAppear {
            if !menu && Self.booted.insert(generation.rawValue).inserted && !reduceMotion {
                booting = true
                pending = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 650_000_000)
                    if !Task.isCancelled { booting = false }
                }
            }
        }
        .onDisappear { pending?.cancel(); opening = nil; booting = false }
        .onReceive(Timer.publish(every: 0.08, on: .main, in: .common).autoconnect()) { _ in
            guard let pad = GCController.controllers().first?.extendedGamepad else { previousInput = 0; return }
            let keys = [pad.dpad.left, pad.dpad.right, pad.dpad.up, pad.dpad.down, pad.buttonA]
            let mask = keys.enumerated().reduce(0) { $1.element.isPressed ? $0 | (1 << $1.offset) : $0 }
            let pressed = mask & ~previousInput
            previousInput = mask
            guard !busy, !booting, opening == nil else { return }
            if pressed & 3 != 0 { stepCategory(pressed & 1 != 0 ? -1 : 1) }
            if pressed & 12 != 0 { stepItem(pressed & 4 != 0 ? -1 : 1) }
            if pressed & 16 != 0, let item = visible.first(where: { $0.id == selected }) { activate(item) }
        }
    }

    private func categoryTabs(icons: Bool) -> some View {
        HStack(spacing: 10) {
            ForEach(groups, id: \.self) { group in
                Button {
                    category = group
                    focused = nil
                } label: {
                    categoryLabel(group, active: group == current, icon: icons)
                }.accessibilityAddTraits(group == current ? .isSelected : [])
            }
        }
    }

    private func categoryLabel(_ group: String, active: Bool, icon showIcon: Bool) -> some View {
        let games = group == "Game"
        let icon = games ? (menu ? "pause.circle" : "opticaldisc")
            : ["Graphics": "display", "Controls": "gamecontroller", "Storage": "internaldrive"][group] ?? "memorychip"
        let name = games && !menu ? "Disc Library" : group
        return Group {
            if showIcon { Label(name, systemImage: icon) } else { Text(name) }
        }
        .font(.headline).lineLimit(1).fixedSize()
        .padding(.horizontal, 12).frame(minHeight: 44)
        .foregroundStyle(active ? Color.white : ps1Tint)
        .background(active ? ps1Tint : Color(white: 0.82))
        .border(.white.opacity(0.9)).shadow(color: .black.opacity(0.55), radius: 0, x: 2, y: 2)
    }

    private func row(_ item: LauncherItem) -> some View {
        let active = item.id == selected
        return Button { activate(item) } label: {
            HStack(spacing: 16) {
                Image(systemName: item.icon).font(.system(size: 26, weight: .light))
                    .frame(width: 42).foregroundStyle(Color.indigo)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.system(size: 19, weight: .semibold))
                    if !item.detail.isEmpty { Text(item.detail).font(.caption).opacity(0.82) }
                }
                Spacer(minLength: 4)
            }.padding(.horizontal, 12).padding(.vertical, 9).frame(minHeight: 48)
            .background {
                Rectangle().fill(active ? Color(red: 0.70, green: 0.78, blue: 0.92) : Color(white: 0.77))
                        .border(.white.opacity(0.9), width: 2).shadow(color: .black.opacity(0.6), radius: 0, x: 2, y: 2)
            }.contentShape(Rectangle())
        }
        .disabled(item.action == nil)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityLabel(item.title).accessibilityValue(item.detail)
    }

    private func activate(_ item: LauncherItem) {
        guard !busy, !booting, opening == nil, let action = item.action else { return }
        focused = item.id
        guard item.playable && !reduceMotion else { action(); return }
        opening = item.title
        pending = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 320_000_000)
            guard !Task.isCancelled else { return }
            opening = nil
            action()
        }
    }
    private func stepCategory(_ delta: Int) {
        guard let i = groups.firstIndex(of: current) else { return }
        category = groups[(i + delta + groups.count) % groups.count]
        focused = nil
    }
    private func stepItem(_ delta: Int) {
        let rows = visible.filter { $0.action != nil }
        guard !rows.isEmpty else { return }
        let i = rows.firstIndex(where: { $0.id == selected }) ?? 0
        focused = rows[(i + delta + rows.count) % rows.count].id
    }
}
