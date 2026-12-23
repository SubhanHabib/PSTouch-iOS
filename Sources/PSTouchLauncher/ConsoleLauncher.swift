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
    // A tap still runs `action` (the next value); menus with a list use `choose`.
    let choices: [String]
    let chosen: Int
    let choose: ((Int) -> Void)?
    /// The game on this device: an image file or its folder. The menu reads the picture on the disc and shows
    /// it in its own style; without one it shows its icon.
    public var disc: URL?
    /// A picture made by the host, already in this menu's style (see DiscArt). Used instead of the disc's.
    public var artwork: CGImage?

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

    /// The same row with the game's own picture, read from its disc.
    public func picture(from disc: URL) -> LauncherItem {
        var row = self
        row.disc = disc
        return row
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
    private let given: [LauncherItem]
    let title: String
    let message: String
    let progress: Double?
    let busy: Bool
    let menu: Bool
    @ObservedObject private var icons = DiscIcons.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var category = "Game"
    @State private var places: [String: String] = [:]   // each page keeps its own row
    @State private var choosing: String?                // the setting whose list is open
    @State private var cursor = 0
    @State private var opening: String?
    @State private var booting = false
    @State private var previousInput = ~0   // buttons already held when the screen opens do nothing
    @State private var pending: Task<Void, Never>?
    private static var booted = Set<Int>()

    public init(_ generation: ConsoleGeneration, title: String = "", items: [LauncherItem],
                message: String = "", progress: Double? = nil, busy: Bool = false, menu: Bool = false) {
        self.generation = generation
        self.title = title
        self.given = items
        self.message = message
        self.progress = progress
        self.busy = busy
        self.menu = menu
    }

    /// The host's rows, with the disc pictures that are ready.
    var items: [LauncherItem] {
        given.map { item in
            guard let disc = item.disc, item.artwork == nil else { return item }
            var item = item
            item.artwork = icons.icon(generation, id: item.id, disc: disc)
            return item
        }
    }

    // Saves and the games on this device share one page, as in the other two menus.
    private func page(of item: LauncherItem) -> String {
        item.id == "sync-saves" || item.group == "Storage" ? "Saves" : item.group
    }
    private var groups: [String] {
        let all = items.reduce(into: [String]()) { if !$0.contains(page(of: $1)) { $0.append(page(of: $1)) } }
        return all.filter { $0 != "Saves" } + all.filter { $0 == "Saves" }
    }
    private var current: String { groups.contains(category) ? category : groups.first ?? "Game" }
    private func rows(_ group: String) -> [LauncherItem] {
        let rows = items.filter { page(of: $0) == group }
        return rows.filter { $0.id == "sync-saves" } + rows.filter { $0.id != "sync-saves" }
    }
    private func selected(_ group: String) -> String? {
        let rows = rows(group)
        return rows.contains(where: { $0.id == places[group] }) ? places[group] : rows.first(where: { $0.action != nil })?.id
    }
    private var listed: LauncherItem? { items.first { $0.id == choosing && opensList($0) } }
    private func opensList(_ item: LauncherItem) -> Bool {
        #if os(tvOS)
        return false   // the remote steps through the values
        #else
        return item.choices.count > 1 && item.choose != nil
        #endif
    }

    public var body: some View {
        #if os(tvOS)
        listScreen  // Apple TV: every console uses the list the remote can drive.
        #else
        switch generation {
        case .ps1: listScreen
        case .ps2: PS2Menu(screen: self)
        case .ps3: PS3Menu(screen: self)
        }
        #endif
    }

    private var ps1Tint: Color { Color(red: 0.10, green: 0.17, blue: 0.32) }

    private var listScreen: some View {
        GeometryReader { geo in
            let short = min(geo.size.width, geo.size.height)
            let wide = geo.size.width > 620
            let low = geo.size.height < 480          // a phone on its side: the tabs share the title's line
            let k = min(max(short / 600, 1), 1.4)    // an iPad gets larger text and rows, not a phone's in a corner
            let side: CGFloat = wide ? max(24, min(55, geo.size.width * 0.05)) : 20
            ZStack {
                ConsoleBackdrop()
                VStack(alignment: .leading, spacing: low ? 6 : 14 * k) {
                    Group {
                        HStack(spacing: 16) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("PlayStation")
                                    .font(.system(size: (wide && !low ? 31 : 25) * k, weight: .bold))
                                    .tracking(-1).lineLimit(1).fixedSize()
                                if low, !title.isEmpty { Text(title).font(.subheadline.weight(.semibold)).lineLimit(1) }
                            }
                            Spacer(minLength: 0)
                            if low { tabs(k) } else {
                                Image(systemName: menu ? "pause.circle" : "opticaldisc")
                                    .font(.system(size: 24 * k)).accessibilityHidden(true)
                            }
                        }
                        if !low {
                            if !title.isEmpty { Text(title).font(.system(size: 17 * k, weight: .semibold)) }
                            tabs(k)
                        }
                    }.padding(.horizontal, side)
                    pages(k, side: side)
                    Group {
                        if let progress { ProgressView(value: progress).tint(ps1Tint) }
                        if !message.isEmpty {
                            ScrollView { Text(message).font(.system(size: 13 * k)).frame(maxWidth: .infinity, alignment: .leading) }
                                .frame(maxHeight: 52 * k)
                        }
                    }.padding(.horizontal, side)
                }
                .padding(.top, low ? 8 : 20 * k)
                .frame(maxWidth: 900 * k)
                .disabled(busy || opening != nil || booting || listed != nil)
                .accessibilityHidden(booting || opening != nil || listed != nil)
                if let item = listed { choiceList(item, k) }
                if booting || opening != nil {
                    VStack(spacing: 18) {
                        Image(systemName: opening == nil ? "diamond.fill" : "opticaldisc")
                            .font(.system(size: 44 * k, weight: .light))
                        Text(opening ?? "PlayStation").font(.system(size: 22 * k))
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background { ConsoleBackdrop() }
                }
            }
            #if os(iOS)
            .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { drag in
                // In from the left edge goes back, as everywhere else on iPhone and iPad.
                if drag.startLocation.x < 28, drag.translation.width > 70,
                   abs(drag.translation.height) < drag.translation.width { back() }
            })
            #endif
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
            guard let pad = GCController.controllers().first?.extendedGamepad else { previousInput = ~0; return }
            let keys = [pad.dpad.left, pad.dpad.right, pad.dpad.up, pad.dpad.down, pad.buttonA, pad.buttonB]
            let mask = keys.enumerated().reduce(0) { $1.element.isPressed ? $0 | (1 << $1.offset) : $0 }
            let pressed = mask & ~previousInput
            previousInput = mask
            guard !busy, !booting, opening == nil else { return }
            if let item = listed {
                if pressed & 12 != 0 { cursor = min(max(cursor + (pressed & 4 != 0 ? -1 : 1), 0), item.choices.count - 1); tap() }
                if pressed & 16 != 0 { pick(item, cursor) } else if pressed & 32 != 0 { choosing = nil }
                return
            }
            if pressed & 3 != 0 { stepCategory(pressed & 1 != 0 ? -1 : 1) }
            if pressed & 12 != 0 { stepItem(pressed & 4 != 0 ? -1 : 1) }
            if pressed & 16 != 0, let item = rows(current).first(where: { $0.id == selected(current) }) { activate(item) }
            #if !os(tvOS)
            if pressed & 32 != 0 { back() }
            #endif
        }
    }

    // MARK: pages

    @ViewBuilder private func pages(_ k: CGFloat, side: CGFloat) -> some View {
        #if os(iOS)
        // The system's own paging: a swipe anywhere on the page follows the finger to the next one.
        TabView(selection: Binding(get: { current }, set: { if $0 != current { category = $0; tap() } })) {
            ForEach(groups, id: \.self) { list($0, k, side: side).tag($0) }
        }.tabViewStyle(.page(indexDisplayMode: .never))
        #else
        list(current, k, side: side)
        #endif
    }

    private func list(_ group: String, _ k: CGFloat, side: CGFloat) -> some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 9 * k) {
                    ForEach(rows(group)) { item in
                        row(item, active: item.id == selected(group), k).id(item.id)
                    }
                }.padding(.horizontal, side).padding(.top, 5).padding(.bottom, 24)
            }.onChange(of: places[group]) { id in
                if let id { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { reader.scrollTo(id) } }
            }
        }
    }

    // Narrow screens (a folded phone) drop the icons, then scroll,
    // so a label never breaks mid-word.
    @ViewBuilder private func tabs(_ k: CGFloat) -> some View {
        if groups.count > 1 {
            ViewThatFits(in: .horizontal) {
                categoryTabs(icons: true, k)
                categoryTabs(icons: false, k)
                ScrollViewReader { reader in
                    ScrollView(.horizontal, showsIndicators: false) { categoryTabs(icons: false, k).padding(.trailing, 3) }
                        .onChange(of: category) { group in withAnimation { reader.scrollTo(group, anchor: .center) } }
                }
            }
        }
    }

    private func categoryTabs(icons: Bool, _ k: CGFloat) -> some View {
        HStack(spacing: 10) {
            ForEach(groups, id: \.self) { group in
                Button { show(group) } label: {
                    categoryLabel(group, active: group == current, icon: icons, k)
                }.accessibilityAddTraits(group == current ? .isSelected : []).id(group)
            }
        }
    }

    private func categoryLabel(_ group: String, active: Bool, icon showIcon: Bool, _ k: CGFloat) -> some View {
        let games = group == "Game"
        let icon = games ? (menu ? "pause.circle" : "opticaldisc")
            : ["Graphics": "display", "Controls": "gamecontroller", "Saves": "internaldrive"][group] ?? "memorychip"
        let name = games && !menu ? "Disc Library" : group
        return Group {
            if showIcon { Label(name, systemImage: icon) } else { Text(name) }
        }
        .font(.system(size: 17 * k, weight: .semibold)).lineLimit(1).fixedSize()
        .padding(.horizontal, 12 * k).frame(minHeight: 44 * k)
        .foregroundStyle(active ? Color.white : ps1Tint)
        .background(active ? ps1Tint : Color(white: 0.82))
        .border(.white.opacity(0.9)).compositingGroup().shadow(color: .black.opacity(0.55), radius: 0, x: 2, y: 2)
        .contentShape(Rectangle())
    }

    private func row(_ item: LauncherItem, active: Bool, _ k: CGFloat) -> some View {
        Button { activate(item) } label: {
            HStack(spacing: 14 * k) {
                Group {
                    if let art = item.artwork {     // a memory card icon: its pixels stay square
                        Image(decorative: art, scale: 1).resizable().interpolation(.none).scaledToFit()
                    } else { Image(systemName: item.icon).font(.system(size: 26 * k, weight: .light)) }
                }.frame(width: 42 * k, height: item.artwork == nil ? nil : 42 * k).foregroundStyle(Color.indigo)
                VStack(alignment: .leading, spacing: 2 * k) {
                    Text(item.title).font(.system(size: 19 * k, weight: .semibold)).multilineTextAlignment(.leading)
                    if !item.detail.isEmpty {
                        Text(item.detail).font(.system(size: 14 * k)).multilineTextAlignment(.leading).opacity(0.82)
                    }
                }
                Spacer(minLength: 4)
                if opensList(item) {
                    Image(systemName: "chevron.right").font(.system(size: 15 * k, weight: .semibold))
                        .foregroundStyle(ps1Tint.opacity(0.7))
                }
            }.padding(.horizontal, 12 * k).padding(.vertical, 9 * k).frame(minHeight: 58 * k)
        }
        .buttonStyle(Slab(active: active))
        .disabled(item.action == nil)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityLabel(item.title).accessibilityValue(item.detail)
    }

    // MARK: a setting's values

    private func choiceList(_ item: LauncherItem, _ k: CGFloat) -> some View {
        let values = VStack(spacing: 8 * k) {
            ForEach(item.choices.indices, id: \.self) { i in
                Button { pick(item, i) } label: {
                    HStack {
                        Text(item.choices[i]).font(.system(size: 18 * k, weight: .semibold)).multilineTextAlignment(.leading)
                        Spacer(minLength: 8)
                        if i == item.chosen { Image(systemName: "checkmark").font(.system(size: 16 * k, weight: .bold)) }
                    }.padding(.horizontal, 14 * k).padding(.vertical, 6 * k).frame(minHeight: 48 * k)
                }.buttonStyle(Slab(active: i == cursor))
                    .accessibilityAddTraits(i == item.chosen ? .isSelected : [])
            }
        }.padding(12 * k)
        return ZStack {
            Color.black.opacity(0.4).ignoresSafeArea().onTapGesture { choosing = nil }
                .accessibilityLabel("Close").accessibilityAddTraits(.isButton)
            VStack(alignment: .leading, spacing: 0) {
                Text(item.title).font(.system(size: 17 * k, weight: .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 14 * k).frame(maxWidth: .infinity, minHeight: 40 * k, alignment: .leading)
                    .background(ps1Tint)
                ViewThatFits(in: .vertical) { values; ScrollView { values } }
            }
            .background(Color(white: 0.86)).border(.white.opacity(0.9), width: 2)
            .compositingGroup().shadow(color: .black.opacity(0.6), radius: 0, x: 4, y: 4)
            .frame(maxWidth: 420 * k).padding(16)
        }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { choosing = nil }
    }

    private func pick(_ item: LauncherItem, _ index: Int) {
        choosing = nil
        if index != item.chosen { item.choose?(index) }
        tap()
    }

    /// A light tap when the cursor or page moves.
    private func tap() {
        #if os(iOS)
        UISelectionFeedbackGenerator().selectionChanged()
        #endif
    }

    /// Out of a list, then to the first page, then (over a game) back to the game.
    private func back() {
        guard !busy, !booting, opening == nil else { return }
        if choosing != nil { choosing = nil }
        else if let first = groups.first, current != first { show(first) }
        else if menu, let resume = items.first(where: { $0.id == "resume" }) { activate(resume) }
    }

    private func show(_ group: String) {
        guard group != current else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { category = group }
        tap()
    }

    private func activate(_ item: LauncherItem) {
        guard !busy, !booting, opening == nil, let action = item.action else { return }
        places[page(of: item)] = item.id
        if opensList(item) { cursor = max(item.chosen, 0); choosing = item.id; return }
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
        show(groups[(i + delta + groups.count) % groups.count])
    }
    private func stepItem(_ delta: Int) {
        let rows = rows(current).filter { $0.action != nil }
        guard !rows.isEmpty else { return }
        let i = rows.firstIndex(where: { $0.id == selected(current) }) ?? 0
        places[current] = rows[(i + delta + rows.count) % rows.count].id
        tap()
    }
}

/// The PS1 menu's square-edged grey slab; it sinks into its shadow while a finger is on it.
private struct Slab: ButtonStyle {
    let active: Bool
    func makeBody(configuration: Configuration) -> some View {
        let down = configuration.isPressed
        configuration.label
            .background {
                Rectangle().fill(active || down ? Color(red: 0.70, green: 0.78, blue: 0.92) : Color(white: 0.77))
                    .border(.white.opacity(0.9), width: 2)
                    .shadow(color: .black.opacity(0.6), radius: 0, x: down ? 0 : 2, y: down ? 0 : 2)
            }
            .offset(x: down ? 2 : 0, y: down ? 2 : 0)
            .contentShape(Rectangle())
    }
}
