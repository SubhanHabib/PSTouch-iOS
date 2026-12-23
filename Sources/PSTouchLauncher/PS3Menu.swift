import SwiftUI

/// The PS3's menu. The cursor stays still and the strip and the list move under it.
/// A finger anywhere on the screen moves them; a pad, keyboard or remote steps through them.
struct PS3Menu: View {
    let screen: ConsoleLauncher
    let backdrop: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var category: Int
    @State private var places: [String: Int]            // each category keeps its own row
    @State private var slide = CGSize.zero              // how far a finger has pulled the strip or the list
    @State private var pull: Pull?
    @State private var arriving: CGFloat = 0            // a new category's rows come in from the side
    @State private var panel: Panel?
    @State private var panelPull: CGFloat = 0
    @State private var opening: String?
    @State private var pending: Task<Void, Never>?
    private static var booted = false

    private struct Pull { let sideways: Bool, row: Int }
    private struct Panel: Equatable { let id: String; var index: Int }
    fileprivate struct Entry: Equatable { let name: String; let icon: PS3Icon.Name }
    fileprivate struct Row: Identifiable {
        let id: String, title: String, detail: String
        var icon: PS3Icon.Name
        var item: LauncherItem?
        var stored: [LauncherItem] = []                 // "Manage games" opens these
        var enabled: Bool { item == nil || item?.action != nil }
    }

    init(screen: ConsoleLauncher, category: Int? = nil, row: Int = 0, panel: String? = nil, backdrop: Bool = true) {
        self.screen = screen
        self.backdrop = backdrop
        let shown = Self.entries(screen), at = category ?? Self.home(screen)
        _category = State(initialValue: at)
        _places = State(initialValue: shown.indices.contains(at) ? [shown[at].name: row] : [:])
        _panel = State(initialValue: panel.map { Panel(id: $0, index: 0) })
    }

    // MARK: what goes where

    private static let library: [Entry] = [
        Entry(name: "Home", icon: .user), Entry(name: "Settings", icon: .settings), Entry(name: "Photos", icon: .photo),
        Entry(name: "Music", icon: .music), Entry(name: "Video", icon: .video), Entry(name: "Games", icon: .games)]
    private static func home(_ screen: ConsoleLauncher) -> Int { screen.menu ? 0 : 5 }

    /// Over a game each group of rows is one category, in the order the app sent them.
    private static func entries(_ screen: ConsoleLauncher) -> [Entry] {
        guard screen.menu else { return library }
        let groups = screen.items.reduce(into: [String]()) { if !$0.contains($1.group) { $0.append($1.group) } }
        return groups.map { Entry(name: $0, icon: ["Game": .games, "Graphics": .display, "Controls": .games][$0] ?? .settings) }
    }
    private var entries: [Entry] { Self.entries(screen) }
    private var current: Int { min(max(category, 0), max(entries.count - 1, 0)) }
    private var entry: Entry { entries.indices.contains(current) ? entries[current] : Entry(name: "Game", icon: .games) }

    private static func isControl(_ item: LauncherItem) -> Bool {
        item.group == "Controls" || ["touch", "steer", "controller"].contains { item.id.lowercased().contains($0) }
    }
    /// Games holds everything about games and saves; Settings only what changes how a game looks and plays.
    private var rows: [Row] {
        let items = screen.items
        func row(_ item: LauncherItem, _ icon: PS3Icon.Name) -> Row {
            let title = item.playable && item.title.hasPrefix("Play ") ? String(item.title.dropFirst(5)) : item.title
            return Row(id: item.id, title: title, detail: item.detail, icon: icon, item: item)
        }
        if screen.menu {
            let found = items.filter { $0.group == entry.name }
            let icon = entry.name == "Game" ? .games : entry.icon
            return (found.filter { $0.id == "resume" } + found.filter { $0.id != "resume" && $0.id != "quit" }
                    + found.filter { $0.id == "quit" }).map { row($0, icon) }
        }
        let stored = items.filter { $0.group == "Storage" }, syncs = items.filter { $0.id == "sync-saves" }
        switch entry.name {
        case "Games":
            var found = items.filter { $0.group == "Game" }.map { row($0, .games) } + syncs.map { row($0, .update) }
            if !stored.isEmpty {
                found.append(Row(id: "manage-games", title: "Manage games",
                                 detail: stored.first { $0.id.hasSuffix("free") }?.detail ?? "", icon: .display, stored: stored))
            }
            return found
        case "Settings":
            let found = items.filter { $0.group != "Game" && $0.group != "Storage" && $0.id != "sync-saves" }
            return found.filter { !Self.isControl($0) }.map { row($0, .display) } + found.filter(Self.isControl).map { row($0, .games) }
        case "Home":
            let info = Bundle.main.infoDictionary ?? [:]
            let version = info["CFBundleShortVersionString"] as? String ?? "", build = info["CFBundleVersion"] as? String ?? ""
            return [Row(id: "version", title: "NFS PS3 Recomps", detail: version.isEmpty ? "" : "\(version) (\(build))", icon: .user)]
        default:
            return [Row(id: "empty", title: "No \(entry.name.lowercased()) in this library", detail: "", icon: entry.icon)]
        }
    }
    private func index(_ rows: [Row]) -> Int { min(max(places[entry.name] ?? 0, 0), max(rows.count - 1, 0)) }

    // MARK: the screen

    var body: some View {
        GeometryReader { geo in
            let safe = geo.safeAreaInsets
            let full = CGSize(width: geo.size.width + safe.leading + safe.trailing, height: geo.size.height + safe.top + safe.bottom)
            let sizes = PS3Sizes(full, geo.size)
            ZStack(alignment: .topLeading) {
                if backdrop { PS3Wave(running: !reduceMotion && !screen.busy && phase == .active) }
                ZStack(alignment: .topLeading) {
                    list(sizes, geo.size)
                    strip(sizes)
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                .offset(x: safe.leading, y: safe.top)
                .frame(width: full.width, height: full.height, alignment: .topLeading)
                .menuDrag(enabled: panel == nil && !blocked, changed: { drag($0, sizes) }, ended: { release($0, sizes) }, cancelled: settle)
                .accessibilityHidden(panel != nil || opening != nil)
                clock(sizes, safe).frame(width: full.width, alignment: .trailing).padding(.top, safe.top + full.height * 0.03)
                status(full, safe)
                side(sizes, full, safe)
                if let opening {
                    Text(opening).font(sizes.font(sizes.launch)).foregroundStyle(.white).multilineTextAlignment(.center)
                        .padding(24).frame(width: full.width, height: full.height).background(Color.black).transition(.opacity)
                }
            }
            .frame(width: full.width, height: full.height)
            .ignoresSafeArea()
        }
        .background(backdrop ? Color.black.ignoresSafeArea() : nil)
        .foregroundStyle(PS3Icon.ink)
        .buttonStyle(PS3Press())
        .environment(\.colorScheme, .dark)
        .environment(\.layoutDirection, .leftToRight)
        .menuInput(leaves: panel == nil && !screen.menu, key)
        .onAppear(perform: boot)
        .onDisappear { pending?.cancel(); opening = nil }
        .onChange(of: screen.menu) { _ in category = Self.home(screen); places = [:]; panel = nil; slide = .zero; pull = nil }
    }

    private func boot() {
        guard !screen.menu, !Self.booted, backdrop else { return }
        Self.booted = true
        if !reduceMotion { cover("PlayStation 3", for: 0.9) {} }
    }

    private var ease: Animation? { reduceMotion ? nil : .timingCurve(0.2, 0.8, 0.2, 1, duration: 0.32) }
    private var quick: Animation? { reduceMotion ? nil : .easeOut(duration: 0.2) }
    private var spring: Animation? { reduceMotion ? nil : .interpolatingSpring(mass: 1, stiffness: 170, damping: 26) }

    private func strip(_ s: PS3Sizes) -> some View {
        ForEach(Array(entries.enumerated()), id: \.element.name) { i, entry in
            let active = i == current
            Button { show(i) } label: {
                VStack(spacing: 0) {
                    PS3Icon(name: entry.icon).frame(width: s.step * 0.85, height: s.icon)
                        .shadow(color: .black.opacity(0.9), radius: 1.5, y: 1)
                        .opacity(active ? 0.86 : 0.6).scaleEffect(active ? 1 : 0.8)
                    Text(entry.name).font(s.font(s.title)).lineLimit(1).fixedSize().modifier(PS3Lift())
                        .frame(height: s.title * 1.25).opacity(active ? 1 : 0)
                }.frame(width: s.step, height: s.icon + 25.6, alignment: .top).contentShape(Rectangle())
            }
            .accessibilityLabel(entry.name).accessibilityAddTraits(active ? .isSelected : [])
            .offset(x: s.anchor + (CGFloat(i - current) - 0.5) * s.step + slide.width, y: s.strip)
            .animation(quick, value: active)
        }
    }

    private func list(_ s: PS3Sizes, _ area: CGSize) -> some View {
        let rows = rows, at = index(rows), line = s.strip + s.head, left = s.anchor - s.indent
        return ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
                Button { move(to: i, of: rows); open(row) } label: { label(row, selected: i == at, s) }
                    .disabled(!row.enabled || screen.busy)
                    .opacity(row.enabled && !screen.busy ? 1 : 0.6)
                    .accessibilityLabel(row.title).accessibilityValue(row.detail)
                    .accessibilityAddTraits(i == at ? .isSelected : [])
                    .frame(width: max(0, area.width * 0.95 - left), height: s.row, alignment: .leading)
                    .offset(x: left + arriving, y: line + CGFloat(i - at) * s.row + slide.height)
                    .allowsHitTesting(i >= at)          // rows past the cursor lie behind the strip
            }.opacity(1 - min(1, abs(arriving) / 60))
        }
        .frame(width: area.width, height: area.height)
        .mask {
            LinearGradient(stops: [.init(color: .clear, location: (line - 14) / area.height), .init(color: .black, location: line / area.height),
                                   .init(color: .black, location: 0.82), .init(color: .clear, location: 0.94)],
                           startPoint: .top, endPoint: .bottom)
        }
    }

    private func label(_ row: Row, selected: Bool, _ s: PS3Sizes) -> some View {
        HStack(spacing: 0) {
            Group {
                if let art = row.item?.artwork { Image(decorative: art, scale: 1).resizable().interpolation(.high).scaledToFit() }
                else { PS3Icon(name: row.icon) }
            }
            .frame(width: s.rowIcon, height: s.rowIconHeight)
            .shadow(color: .black.opacity(0.9), radius: 1.5, y: 1)
            .opacity(selected ? 1 : 0.58).scaleEffect(selected ? 1 : 0.76)
            VStack(alignment: .leading, spacing: 2) {
                let title = Text(row.title).font(s.font(s.text)).lineLimit(2).minimumScaleFactor(0.8)
                if selected { title.modifier(PS3Glow(still: reduceMotion)) } else { title.modifier(PS3Lift()) }
                if !row.detail.isEmpty { Text(row.detail).font(s.font(s.text * 0.82)).lineLimit(2).minimumScaleFactor(0.8).modifier(PS3Lift()) }
            }.multilineTextAlignment(.leading).padding(.leading, 12.8)
            Spacer(minLength: 0)
        }
        .frame(height: s.row).contentShape(Rectangle())
        .animation(quick, value: selected)
    }

    // The clock's box runs off the right edge, unless a camera or a rounded corner is there: then it closes.
    private func clock(_ s: PS3Sizes, _ safe: EdgeInsets) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { time in
            let em = s.clock, closed = safe.trailing > 0
            Text(Self.day.string(from: time.date) + " " + Self.hour.string(from: time.date))
                .font(s.font(em)).tracking(em * 0.08).foregroundStyle(.white).lineLimit(1).modifier(PS3Lift())
                .padding(EdgeInsets(top: em * 0.42, leading: em * 1.15, bottom: em * 0.42, trailing: em * 2.6))
                .background { RoundedRectangle(cornerRadius: 3).strokeBorder(PS3Icon.ink, lineWidth: 1).padding(.trailing, closed ? 0 : -8) }
                .padding(.trailing, closed ? safe.trailing + min(12, safe.trailing) : 0)
        }.allowsHitTesting(false)
    }
    private static let day = formatter("dM"), hour = formatter("jjmm")
    private static func formatter(_ parts: String) -> DateFormatter {
        let formatter = DateFormatter(); formatter.setLocalizedDateFormatFromTemplate(parts); return formatter
    }

    private func status(_ full: CGSize, _ safe: EdgeInsets) -> some View {
        let progress = screen.progress.map { "\(Int(($0 * 100).rounded()))%" } ?? ""
        let text = [screen.menu ? screen.title : "", screen.message, progress].filter { !$0.isEmpty }.joined(separator: " · ")
        return Text(text).font(PS3Sizes.face(min(max(14, full.width * 0.015), 18))).foregroundStyle(.white).lineLimit(3)
            .modifier(PS3Lift())
            .padding(.leading, safe.leading + full.width * 0.06).padding(.trailing, safe.trailing + full.width * 0.06)
            .padding(.bottom, safe.bottom + full.height * 0.04)
            .frame(width: full.width, height: full.height, alignment: .bottomLeading).allowsHitTesting(false)
    }

    // MARK: the panel on the right: a setting's values, or the games to manage

    private struct Choice { let title: String; var detail = ""; var run: (() -> Void)? }
    private func choices(_ row: Row) -> [Choice] {
        if !row.stored.isEmpty { return row.stored.map { Choice(title: $0.title, detail: $0.detail, run: $0.action) } }
        guard let item = row.item, item.choose != nil else { return [] }
        return item.choices.enumerated().map { i, title in
            Choice(title: title) { if i != item.chosen { item.choose?(i) }; close() }
        }
    }
    private var openRow: Row? { rows.first { $0.id == panel?.id } }

    private func side(_ s: PS3Sizes, _ full: CGSize, _ safe: EdgeInsets) -> some View {
        let width = min(full.width * 0.78, min(max(240, full.width * 0.28), 380)) + safe.trailing
        return ZStack(alignment: .topTrailing) {
            if let row = openRow {
                Color.black.opacity(0.001).onTapGesture(perform: close)
                    .accessibilityLabel("Close").accessibilityAddTraits(.isButton)
                VStack(alignment: .leading, spacing: 0) {
                    Text(row.title).font(s.font(s.text * 0.84)).modifier(PS3Lift())
                        .padding(EdgeInsets(top: 0, leading: 18, bottom: 10, trailing: 18))
                    ScrollViewReader { reader in
                        ScrollView(showsIndicators: false) {
                            VStack(spacing: 0) {
                                ForEach(Array(choices(row).enumerated()), id: \.offset) { i, choice in
                                    self.choice(choice, selected: i == panel?.index, s) { panel?.index = i; choice.run?() }.id(i)
                                }
                            }.padding(.bottom, 24 + safe.bottom)
                        }
                        .onAppear { reader.scrollTo(panel?.index ?? 0) }
                        .onChange(of: panel?.index) { at in if let at { withAnimation(quick) { reader.scrollTo(at) } } }
                    }
                }
                .padding(.top, safe.top + full.height * 0.09).padding(.trailing, safe.trailing)
                .frame(width: width, height: full.height, alignment: .topLeading)
                .background(Color(red: 16 / 255, green: 6 / 255, blue: 6 / 255).opacity(0.86))
                .overlay(alignment: .leading) { Color(red: 220 / 255, green: 220 / 255, blue: 225 / 255).opacity(0.35).frame(width: 1) }
                .offset(x: panelPull)
                .transition(.move(edge: .trailing))
                .accessibilityAddTraits(.isModal).accessibilityAction(.escape, close)
            }
        }
        .frame(width: full.width, height: full.height, alignment: .topTrailing)
        #if !os(tvOS)
        .simultaneousGesture(DragGesture(minimumDistance: 12, coordinateSpace: .global).onChanged { drag in
            if abs(drag.translation.width) > abs(drag.translation.height) || panelPull > 0 { panelPull = max(0, drag.translation.width) }
        }.onEnded { drag in
            guard panelPull > 0 else { return }
            if drag.translation.width > 60 || drag.predictedEndTranslation.width > 140 { close() }
            else { withAnimation(spring) { panelPull = 0 } }
        }, including: panel == nil ? .none : .all)
        #endif
        .allowsHitTesting(panel != nil)
    }

    private func choice(_ choice: Choice, selected: Bool, _ s: PS3Sizes, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(alignment: .leading, spacing: 2) {
                let title = Text(choice.title).font(s.font(s.text))
                if selected { title.modifier(PS3Glow(still: true)) } else { title.modifier(PS3Lift()) }
                if !choice.detail.isEmpty { Text(choice.detail).font(s.font(s.text * 0.82)).modifier(PS3Lift()) }
            }
            .multilineTextAlignment(.leading).padding(.horizontal, 18).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: max(46, s.text * 2.5), alignment: .leading)
            .background(Color.white.opacity(selected ? 0.16 : 0)).contentShape(Rectangle())
        }
        .disabled(choice.run == nil).opacity(choice.run == nil ? 0.6 : 1)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func close() {
        withAnimation(reduceMotion ? nil : .timingCurve(0.2, 0.8, 0.2, 1, duration: 0.24)) { panel = nil; panelPull = 0 }
    }

    // MARK: moving

    private var blocked: Bool { screen.busy || opening != nil }

    private func show(_ i: Int) {
        let next = min(max(i, 0), entries.count - 1), way: CGFloat = next > current ? 1 : -1
        guard next != current else { withAnimation(spring) { slide = .zero }; return }
        // The rows change at once and slide in; the strip glides from wherever the finger left it.
        arriving = reduceMotion ? 0 : way * 60
        withAnimation(ease) { category = next; slide = .zero }
        withAnimation(reduceMotion ? nil : .timingCurve(0.2, 0.8, 0.2, 1, duration: 0.26)) { arriving = 0 }
        menuTick()
    }
    private func move(to i: Int, of rows: [Row]) {
        let next = min(max(i, 0), max(rows.count - 1, 0)), changed = next != index(rows)
        withAnimation(spring) { places[entry.name] = next; slide = .zero }
        if changed { menuTick() }
    }

    private func drag(_ drag: MenuDrag, _ s: PS3Sizes) {
        guard !blocked, panel == nil else { return }
        let rows = rows
        if pull == nil { pull = Pull(sideways: abs(drag.move.width) >= abs(drag.move.height), row: index(rows)) }
        guard let pull else { return }
        if pull.sideways {
            let end = (drag.move.width > 0 && current == 0) || (drag.move.width < 0 && current == entries.count - 1)
            slide = CGSize(width: drag.move.width * (end ? 0.3 : 1), height: 0)
            return
        }
        // Past the first or last row the list gives a little.
        let from = CGFloat(pull.row) * s.row, last = CGFloat(rows.count - 1) * s.row
        var at = from - drag.move.height
        if at < 0 { at *= 0.3 } else if at > last { at = last + (at - last) * 0.3 }
        let near = min(max(Int((at / s.row).rounded()), 0), max(rows.count - 1, 0))
        if near != index(rows) { places[entry.name] = near; menuTick() }
        slide = CGSize(width: 0, height: CGFloat(near) * s.row - at)
    }

    private func release(_ drag: MenuDrag, _ s: PS3Sizes) {
        self.drag(drag, s)          // a flick can end before it was seen to move
        guard let was = pull else { return settle() }
        pull = nil
        let rows = rows
        guard was.sideways else {
            move(to: Int(((CGFloat(was.row) * s.row - drag.end.height) / s.row).rounded()), of: rows)
            return
        }
        let dx = drag.move.width
        if screen.menu, drag.start.x < 28, dx > 60 { withAnimation(spring) { slide = .zero }; back(); return }
        var steps = Int(((dx + (drag.end.width - dx) * 0.44) / s.step).rounded())
        if steps == 0, abs(dx) > 36 || drag.flicked { steps = dx > 0 ? 1 : -1 }
        show(current - steps)
    }
    private func settle() {
        guard pull != nil || slide != .zero else { return }
        if pull == nil { return }   // already on its way
        pull = nil
        withAnimation(spring) { slide = .zero }
    }

    private func key(_ key: MenuKey) {
        guard !blocked else { return }
        if let row = openRow, let at = panel?.index {
            let choices = choices(row)
            switch key {
            case .up, .down: panel?.index = min(max(at + (key == .up ? -1 : 1), 0), choices.count - 1); menuTick()
            case .enter: if choices.indices.contains(at) { choices[at].run?() }
            case .left, .back: close()
            default: break
            }
            return
        }
        let rows = rows, at = index(rows)
        switch key {
        case .left: show(current - 1)
        case .right: show(current + 1)
        case .up: move(to: at - 1, of: rows)
        case .down: move(to: at + 1, of: rows)
        case .enter: if rows.indices.contains(at) { open(rows[at]) }
        case .back: back()
        case .extra: break
        }
    }
    private func back() {
        if panel != nil { close() }
        else if screen.menu, let resume = screen.items.first(where: { $0.id == "resume" }) { resume.action?() }
    }

    private func open(_ row: Row) {
        guard !blocked, row.enabled else { return }
        if !row.stored.isEmpty || (row.item?.choices.count ?? 0) > 1 && row.item?.choose != nil {
            panelPull = 0
            let at = row.stored.isEmpty ? max(row.item?.chosen ?? 0, 0) : 0
            withAnimation(reduceMotion ? nil : .timingCurve(0.2, 0.8, 0.2, 1, duration: 0.24)) { panel = Panel(id: row.id, index: at) }
            return
        }
        guard let action = row.item?.action else { return }
        if row.item?.playable == true, !reduceMotion { cover(row.title, for: 0.45, then: action) } else { action() }
    }
    private func cover(_ title: String, for seconds: Double, then action: @escaping () -> Void) {
        opening = title
        pending = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            opening = nil
            action()
        }
    }
}

/// Sizes from the whole screen's width, and heights from the part a camera or home bar leaves free.
struct PS3Sizes {
    let step, anchor, icon, strip, head, row, rowIcon, rowIconHeight, text, title, clock, indent, launch: CGFloat

    init(_ full: CGSize, _ area: CGSize) {
        func fit(_ low: CGFloat, _ part: CGFloat, _ high: CGFloat) -> CGFloat { min(max(low, full.width * part / 100), high) }
        launch = fit(24, 3, 36)
        if full.width > full.height {
            step = fit(68, 11, 145); anchor = fit(65, 26, 480); icon = fit(34, 6.2, 78); strip = area.height * 0.21
            head = icon + 43.2; row = fit(48, 7, 84); rowIcon = step * 0.66; rowIconHeight = fit(40, 5.3, 64)
            text = fit(15, 2, 26); title = fit(12, 1.5, 20); clock = fit(12, 1.4, 18); indent = step * 0.33
        } else {
            step = fit(72, 20.5, 140); anchor = full.width * 0.22; icon = fit(50, 14.4, 84); strip = area.height * 0.15
            head = icon + 57.6; row = fit(68, 19.4, 96); rowIcon = fit(56, 16.4, 84); rowIconHeight = fit(44, 12.8, 66)
            text = fit(16, 4.6, 25); title = fit(13, 3.6, 20); clock = fit(13, 2.2, 18); indent = rowIcon / 2
        }
    }
    func font(_ size: CGFloat) -> Font { Self.face(size) }
    static func face(_ size: CGFloat) -> Font { .custom("Arial", fixedSize: size) }
}

/// Dark behind the letters, so they read over the wave.
private struct PS3Lift: ViewModifier {
    func body(content: Content) -> some View { content.shadow(color: .black.opacity(0.95), radius: 2, x: 1, y: 2) }
}

/// The chosen row's slow white glow.
private struct PS3Glow: ViewModifier {
    let still: Bool
    @State private var bright = false
    func body(content: Content) -> some View {
        let on = bright || still
        content
            .shadow(color: .white.opacity(on ? 0.75 : 0.35), radius: on ? 1.5 : 1)
            .shadow(color: .white.opacity(on ? 0.55 : 0.2), radius: on ? 4 : 2.5)
            .shadow(color: .white.opacity(on ? 0.35 : 0), radius: on ? 7 : 2.5)
            .animation(still ? nil : .easeInOut(duration: 1.1).repeatForever(autoreverses: true), value: bright)
            .onAppear { bright = true }
    }
}

private struct PS3Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.brightness(configuration.isPressed ? 0.12 : 0)
    }
}
