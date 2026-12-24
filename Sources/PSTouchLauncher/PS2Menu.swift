import SwiftUI

/// The PS2's menus: the orbit and its two words, the Browser's discs, System Configuration's
/// crystal wheel, and the glass cubes over a paused game. The look follows ps2ui by t1mdurden
/// (MIT, see THIRD_PARTY_NOTICES.md); the layouts for a phone and an iPad are ours.
struct PS2Menu: View {
    enum Place { case home, version, browser, setup, pause }
    let screen: ConsoleLauncher
    /// False holds everything still, for pictures.
    let moving: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var place: Place
    @State private var word = 0                 // the main menu's choice
    @State private var tile = 0                 // the Browser's or the pause menu's
    @State private var page: Int                // System Configuration's
    @State private var row: Int                 // -1 is the page names above the rows
    @State private var choosing: Int?           // the value the cursor is on in an open list
    @State private var pull: CGFloat = 0        // how far a finger has moved the page
    @State private var swiped = Date.distantPast
    #if !os(tvOS)
    @GestureState private var down = false
    #endif
    @State private var arrived: Bool
    @State private var opened: Date?
    @State private var opening: String?
    @State private var boot: Date?
    @State private var pending: Task<Void, Never>?
    private static var booted = false

    init(screen: ConsoleLauncher, place: Place? = nil, page: Int = 0, row: Int = 0, choosing: Int? = nil, moving: Bool = true) {
        self.screen = screen
        self.moving = moving
        _place = State(initialValue: place ?? (screen.menu ? .pause : .home))
        _page = State(initialValue: page)
        _row = State(initialValue: row)
        _choosing = State(initialValue: choosing)
        _arrived = State(initialValue: !moving)
    }

    // MARK: what goes where

    private struct Page { let name: String, hue: Double, rows: [LauncherItem] }
    private struct Tile: Identifiable {
        let id: String, title: String, detail: String
        var item: LauncherItem?
        var page: Int?
        var tint = PS2.glass
        var enabled: Bool { page != nil || item?.action != nil }
    }
    private var pages: [Page] {
        let rest = screen.items.filter { $0.group != "Game" }
        func saves(_ item: LauncherItem) -> Bool { item.id == "sync-saves" || item.group == "Storage" }
        return [Page(name: "Graphics", hue: 200, rows: rest.filter { !saves($0) && $0.group != "Controls" }),
                Page(name: "Controls", hue: 180, rows: rest.filter { !saves($0) && $0.group == "Controls" }),
                Page(name: "Saves", hue: 245, rows: rest.filter { $0.id == "sync-saves" } + rest.filter { $0.id != "sync-saves" && saves($0) })]
            .filter { !$0.rows.isEmpty }
    }
    private var tiles: [Tile] {
        let games = screen.items.filter { $0.group == "Game" }
        func tile(_ item: LauncherItem) -> Tile {
            Tile(id: item.id, title: Self.name(item), detail: item.detail, item: item, tint: item.id == "resume" ? PS2.lit : PS2.glass)
        }
        guard screen.menu else { return games.map(tile) }
        return games.filter { $0.id != "quit" }.map(tile)
            + pages.enumerated().map { i, page in
                Tile(id: "page-" + page.name, title: page.name, detail: page.rows.prefix(3).map(\.title).joined(separator: ", "), page: i)
            } + games.filter { $0.id == "quit" }.map(tile)
    }
    private static func name(_ item: LauncherItem) -> String {
        let title = item.playable && item.title.hasPrefix("Play ") ? String(item.title.dropFirst(5)) : item.title
        return title.replacingOccurrences(of: "Need for Speed", with: "Need\u{a0}for\u{a0}Speed")   // never broken over two lines
    }
    private var shown: Page? { pages.indices.contains(page) ? pages[page] : pages.first }
    private func lists(_ item: LauncherItem) -> Bool { item.choices.count > 1 && item.choose != nil }
    private var running: Bool { moving && !reduceMotion && !screen.busy && phase != .background }
    private var blocked: Bool { screen.busy || opening != nil || boot != nil }

    // MARK: the screen

    var body: some View {
        GeometryReader { geo in
            let safe = geo.safeAreaInsets
            let full = CGSize(width: geo.size.width + safe.leading + safe.trailing, height: geo.size.height + safe.top + safe.bottom)
            let s = PS2Sizes(full, safe)
            ZStack(alignment: .topLeading) {
                PS2Ground(kind: place == .browser ? .fog : place == .setup || place == .pause ? .nebula : .void)
                Group {
                    switch place {
                    case .home, .version: home(s)
                    case .browser: browser(s, "Browser")
                    case .pause: browser(s, screen.title)
                    case .setup: setup(s)
                    }
                }
                .transition(.opacity)
                .accessibilityHidden(opening != nil || boot != nil)
                if let opening {
                    Text(opening).font(PS2.font(s.text * 1.25)).foregroundStyle(PS2.ink).multilineTextAlignment(.center)
                        .padding(24).frame(width: full.width, height: full.height).background(Color(hex: 0x010203)).transition(.opacity)
                }
                if let boot {
                    PS2Boot(started: boot).onTapGesture(perform: skip)
                        .accessibilityElement().accessibilityLabel("PlayStation 2. Tap to skip.").accessibilityAddTraits(.isButton)
                }
            }
            .frame(width: full.width, height: full.height)
            .ignoresSafeArea()
        }
        .background(Color.black.ignoresSafeArea())
        .foregroundStyle(PS2.ink)
        .buttonStyle(PS2Press())
        .environment(\.colorScheme, .dark)
        .environment(\.layoutDirection, .leftToRight)
        .menuInput(leaves: place == .home, key)
        #if !os(tvOS)
        // A call or a system gesture can take the finger away: settle as if it had not moved.
        .onChange(of: down) { if !$0 { DispatchQueue.main.async { if pull != 0 { settle() } } } }
        #endif
        .onAppear(perform: start)
        .onDisappear { pending?.cancel(); opening = nil; boot = nil }
        .onChange(of: screen.menu) { menu in place = menu ? .pause : .home; tile = 0; choosing = nil; pull = 0 }
    }

    private func start() {
        guard moving else { return }
        guard !screen.menu, !Self.booted, !reduceMotion else { return arrive() }
        Self.booted = true
        boot = Date()
        wait(PS2Boot.length, then: skip)
    }
    private func skip() {
        guard boot != nil else { return }
        pending?.cancel()
        boot = nil
        arrive()
    }
    private func arrive() { withAnimation(reduceMotion ? nil : .timingCurve(0.16, 1, 0.3, 1, duration: 1.1)) { arrived = true } }

    private func hints(_ s: PS2Sizes, _ left: [Hint], _ right: Hint? = nil) -> some View {
        HStack(spacing: s.text * 0.94 * 2.2) {
            ForEach(left, id: \.words) { hint($0, s) }
            Spacer(minLength: 0)
            if let right { hint(right, s) }
        }
        .frame(height: s.text * 2.2)
        .padding(.leading, s.left).padding(.trailing, s.right).padding(.bottom, s.safe.bottom + s.text * 0.5)
        .frame(width: s.full.width, height: s.full.height, alignment: .bottom)
    }
    private struct Hint { let sign: PS2Glyph.Name, words: String, run: () -> Void }
    private func hint(_ hint: Hint, _ s: PS2Sizes) -> some View {
        let em = s.text * 0.94
        return Button { if !blocked { hint.run() } } label: {
            HStack(spacing: em * 0.4) {
                PS2Glyph(name: hint.sign).frame(width: em, height: em)
                Text(hint.words).font(PS2.font(em)).lineLimit(1).fixedSize().modifier(PS2Print())
            }.padding(.horizontal, 10).padding(.vertical, 14).contentShape(Rectangle())
        }.padding(.horizontal, -10).padding(.vertical, -14)
    }
    private var enter: Hint { Hint(sign: .cross, words: "Enter") { key(.enter) } }
    private var back: Hint { Hint(sign: .circle, words: "Back") { key(.back) } }

    // MARK: the main menu

    private static let words = ["Browser", "System Configuration"]

    private func home(_ s: PS2Sizes) -> some View {
        let u = s.unit, version = place == .version
        let x = min(s.full.width * 0.4875, s.full.width - 186 * u), text = max(13, 16.5 * u)
        let line = max(44, 21 * u), y = s.full.height * 0.48
        let ball = 104 * u
        return ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle())
                .menuDrag(enabled: !version && !blocked, changed: { drag in
                    if abs(drag.move.height) > 18 { choose(word: drag.move.height > 0 ? 1 : 0) }
                }, ended: { drag in
                    if abs(drag.end.height) > 18, abs(drag.end.height) > abs(drag.end.width) { choose(word: drag.end.height > 0 ? 1 : 0) }
                }, cancelled: {})
            PS2Orbit(running: running)
                .modifier(PS2Dash(at: CGFloat(version ? 0 : word), step: line))
                .frame(width: ball, height: ball)
                .scaleEffect(arrived ? 1 : 2.6).opacity(arrived ? 1 : 0)
                .offset(x: x - 6 * u - ball, y: y - line / 2 - ball / 2)
                .allowsHitTesting(false)
            if version { about(s).transition(.opacity) } else {
                ForEach(0..<2, id: \.self) { i in
                    Button { choose(word: i); enterWord() } label: {
                        Text(Self.words[i]).font(PS2.font(text)).lineLimit(1).fixedSize()
                            .foregroundStyle(i == word ? PS2.focus : PS2.ink3).modifier(PS2Print())
                            .frame(height: line)
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .accessibilityAddTraits(i == word ? .isSelected : [])
                    .frame(width: s.full.width - x - s.right)
                    .offset(x: x, y: i == 0 ? y - line : y)
                }
                .opacity(arrived ? 1 : 0).animation(reduceMotion ? nil : .easeOut(duration: 0.5).delay(0.5), value: arrived)
                .transition(.opacity)
            }
            if version { hints(s, [back]) }
            else { hints(s, [enter], Hint(sign: .triangle, words: "Version") { key(.extra) }).opacity(arrived ? 1 : 0) }
        }
        #if !os(tvOS)
        .simultaneousGesture(edge { if version { key(.back) } }, including: version ? .all : .subviews)
        #endif
    }

    private func about(_ s: PS2Sizes) -> some View {
        let u = s.unit, info = Bundle.main.infoDictionary ?? [:], small = min(13 * u, 13 * 1.6)
        let rows = [("Console", "PlayStation 2"), ("Launcher", info["CFBundleShortVersionString"] as? String ?? ""),
                    ("Build", info["CFBundleVersion"] as? String ?? "")].filter { !$0.1.isEmpty }
        return VStack(alignment: .leading, spacing: 14 * u) {
            Text("Version Information").font(PS2.font(14 * u)).foregroundStyle(PS2.focus)
            Grid(alignment: .leading, horizontalSpacing: 12 * u, verticalSpacing: 7 * u) {
                ForEach(rows, id: \.0) { row in
                    GridRow {
                        Text(row.0).foregroundStyle(PS2.ink2).gridColumnAlignment(.trailing)
                        Text(row.1)
                    }
                }
            }.font(PS2.font(max(13, small)))
        }
        .lineLimit(1).modifier(PS2Print())
        .offset(x: min(s.full.width * 0.4875, s.full.width - 186 * u), y: s.full.height * 0.48 - 26 * u)
    }

    private func choose(word i: Int) {
        guard i != word else { return }
        withAnimation(reduceMotion ? nil : .timingCurve(0.4, 0, 0.2, 1, duration: 0.6)) { word = i }
        menuTick()
    }
    private func enterWord() { if word == 0 { tile = 0; go(.browser) } else { configure(0) } }

    private func go(_ next: Place) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) { place = next; pull = 0; choosing = nil }
    }
    private func configure(_ i: Int) { page = i; row = 0; opened = Date(); go(.setup) }

    // MARK: discs and cubes

    private func browser(_ s: PS2Sizes, _ heading: String) -> some View {
        let tiles = tiles, pause = place == .pause, count = s.columns(pause ? tiles.count : nil), at = min(tile, tiles.count - 1)
        let top = s.safe.top + s.text * 3, low = s.hints + s.text * 2.6
        let line = !screen.message.isEmpty ? screen.message : tiles.indices.contains(at) ? tiles[at].detail : ""
        return ZStack(alignment: .topLeading) {
            title(heading, s)
            ScrollViewReader { reader in
                GeometryReader { area in
                    ScrollView(showsIndicators: false) {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: count), spacing: s.text) {
                            ForEach(Array(tiles.enumerated()), id: \.element.id) { i, item in
                                Button { tap { tile = i; open(item) } } label: { face(item, chosen: i == at, s) }
                                    .disabled(!item.enabled || screen.busy).opacity(item.enabled ? 1 : 0.45)
                                    .accessibilityElement(children: .ignore)
                                    .accessibilityLabel(item.title).accessibilityValue(item.detail)
                                    .accessibilityAddTraits(i == at ? [.isButton, .isSelected] : .isButton)
                                    .id(i)
                            }
                        }
                        .padding(EdgeInsets(top: s.text, leading: s.left, bottom: 28, trailing: s.right))
                        .frame(minHeight: pause ? area.size.height : nil)       // few enough to sit in the middle
                    }
                }
                .mask {
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 18)
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 28)
                    }
                }
                .onChange(of: tile) { i in withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { reader.scrollTo(i) } }
            }
            .frame(width: s.full.width, height: max(0, s.full.height - top - low)).offset(y: top)
            status(line, s).padding(.leading, s.left).padding(.trailing, s.right).padding(.bottom, s.hints)
                .frame(width: s.full.width, height: s.full.height, alignment: .bottomLeading).allowsHitTesting(false)
            hints(s, [enter, back])
        }
        .offset(x: pull)
        #if !os(tvOS)
        .simultaneousGesture(edge { key(.back) })
        #endif
    }

    private func title(_ words: String, _ s: PS2Sizes) -> some View {
        Text(words).font(PS2.font(s.text * 1.25)).foregroundStyle(PS2.title).lineLimit(1).minimumScaleFactor(0.7).modifier(PS2Print())
            .accessibilityAddTraits(.isHeader)
            .padding(.leading, s.left).padding(.trailing, s.right).offset(y: s.safe.top + s.text * 1.1)
    }

    private func face(_ item: Tile, chosen: Bool, _ s: PS2Sizes) -> some View {
        let round = item.item?.playable == true || item.item?.artwork != nil
        return VStack(spacing: s.text * 0.6) {
            ZStack {
                // The cursor is a light behind the object, not a frame.
                EllipticalGradient(stops: [.init(color: Color(hex: 0xfffff2, 0.95), location: 0), .init(color: Color(hex: 0xfffff0, 0.5), location: 0.18),
                                           .init(color: Color(hex: 0xfffff0, 0), location: 0.62)], endRadiusFraction: 0.707)
                    .frame(width: s.disc * (round ? 1.5 : 1.35), height: s.disc * (round ? 1.5 : 1.35)).opacity(!chosen ? 0 : round ? 1 : 0.35)
                Group {
                    if round {
                        PS2Disc(size: s.disc, art: item.item?.artwork, spinning: chosen && running, dim: !chosen)
                    } else {
                        PS2Cube(edge: s.disc / 2, tint: item.tint, running: chosen && running, dim: !chosen)
                    }
                }
            }
            .frame(width: s.disc, height: s.disc)
            Text(item.title.replacingOccurrences(of: "Speed: ", with: "Speed:\n")).font(PS2.font(s.text * 1.05)).foregroundStyle(chosen ? PS2.focus : PS2.ink)
                .lineLimit(3).minimumScaleFactor(0.8).multilineTextAlignment(.center).modifier(PS2Print())
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity).contentShape(Rectangle())
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: chosen)
    }

    private func status(_ words: String, _ s: PS2Sizes) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if !words.isEmpty { Text(words).font(PS2.font(s.text)).lineLimit(3).modifier(PS2Print()) }
            if let progress = screen.progress {
                GeometryReader { bar in
                    Capsule().fill(.white.opacity(0.2))
                    Capsule().fill(PS2.focus).frame(width: bar.size.width * min(max(progress, 0), 1))
                }.frame(height: 6).accessibilityElement().accessibilityLabel("Progress").accessibilityValue("\(Int(progress * 100))%")
            }
        }
    }

    // MARK: System Configuration

    private func setup(_ s: PS2Sizes) -> some View {
        let full = s.full, safe = s.safe, tall = full.height >= full.width
        let clocked = tall || full.height >= 600
        let wheel = tall ? min(full.width * 0.74, full.height * 0.38) : min(full.width * 0.42, full.height * 0.72)
        let wheelX = tall ? (full.width - wheel) / 2 : safe.leading + full.width * 0.02
        let wheelY = tall ? safe.top + s.text * 1.4 : full.height * 0.47 - wheel / 2
        let top = tall ? wheelY + wheel : clocked ? safe.top + full.height * 0.16 : safe.top + s.text * 1.1
        let left = tall ? s.left : full.width * 0.51, bottom = s.hints + (tall || !clocked ? 0 : full.height * 0.03)
        return ZStack(alignment: .topLeading) {
            PS2Wheel(hue: shown?.hue ?? 200, lit: row < 0 ? nil : row % 5, opened: opened, running: running)
                .frame(width: wheel, height: wheel).offset(x: wheelX, y: wheelY)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.8), value: page)
            if clocked { clock(s) }
            VStack(alignment: .leading, spacing: 0) {
                Text("System Configuration").font(PS2.font(s.text * 1.25)).foregroundStyle(PS2.title).lineLimit(1).modifier(PS2Print())
                    .accessibilityAddTraits(.isHeader)
                tabs(s)
                rows(s).offset(x: pull * 0.35).opacity(1 - min(0.5, abs(pull) / 400))
                if !screen.message.isEmpty || screen.progress != nil { status(screen.message, s).padding(.bottom, 6) }
            }
            .frame(width: max(0, full.width - left - s.right), height: max(0, full.height - top - bottom), alignment: .topLeading)
            .offset(x: left, y: top)
            hints(s, [enter, back], pages.count > 1 ? Hint(sign: .triangle, words: pages[(page + 1) % pages.count].name) { key(.extra) } : nil)
        }
        .frame(width: full.width, height: full.height).contentShape(Rectangle())
        #if !os(tvOS)
        .simultaneousGesture(turning)
        #endif
        .accessibilityAction(.escape) { key(.back) }
    }

    private func clock(_ s: PS2Sizes) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { time in
            HStack {
                Text(Self.day.string(from: time.date)); Spacer(); Text(Self.hour.string(from: time.date)).monospacedDigit()
            }.font(PS2.font(s.text * 0.9)).lineLimit(1).modifier(PS2Print())
        }
        .padding(.leading, s.left).padding(.trailing, s.right).offset(y: s.safe.top + s.text * 0.4)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
    private static let day = formatter("yyyy/MM/dd"), hour = formatter("HH:mm:ss")
    private static func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.dateFormat = format; return formatter
    }

    private func tabs(_ s: PS2Sizes) -> some View {
        HStack(spacing: s.text * 1.6) {
            ForEach(Array(pages.enumerated()), id: \.element.name) { i, item in
                Button { tap { turn(to: i, row: row < 0 ? -1 : 0) } } label: {
                    Text(item.name).font(PS2.font(s.text)).lineLimit(1).fixedSize().modifier(PS2Print())
                        .foregroundStyle(i != page ? PS2.ink2 : row < 0 ? PS2.focus : PS2.ink)
                        .padding(.bottom, 4)
                        .overlay(alignment: .bottom) { if i == page { (row < 0 ? PS2.focus : PS2.ink).frame(height: 2) } }
                        .frame(height: 44).padding(.horizontal, s.text * 0.8).contentShape(Rectangle())
                }.padding(.horizontal, -s.text * 0.8)
                    .accessibilityAddTraits(i == page ? .isSelected : [])
            }
        }.padding(.top, s.text * 0.2)
    }

    private func rows(_ s: PS2Sizes) -> some View {
        let rows = shown?.rows ?? []
        return ScrollViewReader { reader in
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { i, item in
                        self.row(item, chosen: i == row, s) { tap { row = i; use(item) } }.id("\(i)")
                        if i == row, let choosing, lists(item) {
                            ForEach(Array(item.choices.enumerated()), id: \.offset) { n, value in
                                Button { tap { pick(item, n) } } label: {
                                    HStack(spacing: s.text * 0.5) {
                                        Text(value).multilineTextAlignment(.leading)
                                        if n == item.chosen { Image(systemName: "checkmark").font(.system(size: s.text * 0.75, weight: .semibold)) }
                                        Spacer(minLength: 0)
                                    }
                                    .font(PS2.font(s.text)).foregroundStyle(n == choosing ? PS2.focus : PS2.ink).modifier(PS2Print())
                                    .padding(.leading, s.text * 1.5).frame(minHeight: 44).contentShape(Rectangle())
                                }.id("\(i).\(n)").accessibilityAddTraits(n == item.chosen ? .isSelected : [])
                            }.transition(.opacity)
                        }
                    }
                }.padding(.horizontal, 24).padding(.bottom, 24)
            }
            .padding(.horizontal, -24)
            .mask {
                VStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 24) }
                    .padding(.horizontal, -60)
            }
            .onChange(of: row) { i in withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { reader.scrollTo("\(max(i, 0))") } }
            .onChange(of: choosing) { n in
                if let n { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { reader.scrollTo("\(row).\(n)") } }
            }
        }
    }

    private func row(_ item: LauncherItem, chosen: Bool, _ s: PS2Sizes, _ run: @escaping () -> Void) -> some View {
        let steps = lists(item), arrows = chosen && steps && choosing == nil
        let value = item.choices.indices.contains(item.chosen) ? item.choices[item.chosen] : item.detail
        return HStack(spacing: 0) {
            Button(action: run) {
                HStack(spacing: s.text) {
                    Text(item.title).foregroundStyle(chosen ? PS2.focus : PS2.ink).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    if !(chosen && choosing != nil && steps) { Text(value).multilineTextAlignment(.trailing).foregroundStyle(PS2.ink) }
                }
                .lineLimit(2).minimumScaleFactor(0.8).font(PS2.font(s.text)).modifier(PS2Print())
                .frame(minHeight: max(46, s.text * 2.5)).contentShape(Rectangle())
            }
            .disabled(item.action == nil || screen.busy).opacity(item.action == nil ? 0.6 : 1)
            .accessibilityLabel(item.title).accessibilityValue(value).accessibilityAddTraits(chosen ? .isSelected : [])
            // Room for the arrows on every row, so a value does not jump as the cursor arrives.
            HStack(spacing: 0) {
                arrow("arrowtriangle.left.fill", "Previous value", .leading, s) { tap { step(item, -1) } }
                arrow("arrowtriangle.right.fill", "Next value", .trailing, s) { tap { step(item, 1) } }
            }.opacity(arrows ? 1 : 0).allowsHitTesting(arrows).accessibilityHidden(!arrows)
                .frame(width: hasLists ? 64 : 0).clipped(antialiased: false).padding(.trailing, hasLists ? -12 : 0)
        }
    }
    private var hasLists: Bool { shown?.rows.contains(where: lists) == true }
    /// The touch area reaches 20 points past the drawn arrow on its outer side.
    private func arrow(_ sign: String, _ label: String, _ outer: Edge.Set, _ s: PS2Sizes, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: sign).font(.system(size: s.text * 0.72)).foregroundStyle(PS2.focus)
                .frame(width: 32, height: 52).padding(outer, 20).contentShape(Rectangle())
        }.accessibilityLabel(label)
    }

    // MARK: doing things

    /// A finger that swiped does not also press the button it started on.
    private func tap(_ run: () -> Void) { if pull == 0, Date().timeIntervalSince(swiped) > 0.3 { run() } }

    private func open(_ item: Tile) {
        guard !blocked, item.enabled else { return }
        if let page = item.page { configure(page); return }
        guard let action = item.item?.action else { return }
        guard item.item?.playable == true, !reduceMotion else { action(); return }
        withAnimation(.easeOut(duration: 0.2)) { opening = item.title }
        wait(0.45) { opening = nil; action() }
    }
    private func wait(_ seconds: Double, then run: @escaping () -> Void) {
        pending?.cancel()
        pending = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            if !Task.isCancelled { run() }
        }
    }

    private func use(_ item: LauncherItem) {
        guard !blocked, item.action != nil else { return }
        guard lists(item) else { item.action?(); return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { choosing = choosing == nil ? max(item.chosen, 0) : nil }
    }
    private func pick(_ item: LauncherItem, _ n: Int) {
        guard !blocked else { return }
        if n != item.chosen { item.choose?(n); menuTick() }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { choosing = nil }
    }
    private func step(_ item: LauncherItem, _ by: Int) {
        guard !blocked, lists(item) else { return }
        item.choose?((max(item.chosen, 0) + by + item.choices.count) % item.choices.count)
        menuTick()
    }
    private func turn(to i: Int, row next: Int = 0) {
        guard pages.indices.contains(i) else { return settle() }
        if i != page { menuTick() }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) { page = i; row = next; choosing = nil; pull = 0 }
    }
    private func settle() { withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.86)) { pull = 0 } }

    #if !os(tvOS)
    /// In from the left edge goes back, as everywhere else on iPhone and iPad.
    private func edge(_ back: @escaping () -> Void) -> some Gesture {
        func ours(_ drag: DragGesture.Value) -> Bool { drag.startLocation.x < 28 && abs(drag.translation.height) < drag.translation.width }
        return DragGesture(minimumDistance: 14, coordinateSpace: .global).updating($down) { _, state, _ in state = true }
            .onChanged { drag in if !blocked, pull != 0 || ours(drag) { pull = max(1, drag.translation.width * 0.35) } }
            .onEnded { drag in
                guard pull != 0 else { return }
                swiped = Date()
                if ours(drag), drag.translation.width > 60 || drag.predictedEndTranslation.width > 140 { back() }
                settle()
            }
    }
    /// Sideways turns System Configuration's pages; from the first page, or in from the edge, it goes back.
    private var turning: some Gesture {
        DragGesture(minimumDistance: 14, coordinateSpace: .global).updating($down) { _, state, _ in state = true }.onChanged { drag in
            guard !blocked, pull != 0 || abs(drag.translation.width) > abs(drag.translation.height) * 1.4 else { return }
            pull = page == pages.count - 1 && drag.translation.width < 0 ? drag.translation.width * 0.3 : drag.translation.width
        }.onEnded { drag in
            guard pull != 0 else { return }
            swiped = Date()
            let far = drag.translation.width, end = drag.predictedEndTranslation.width
            guard abs(far) > 60 || (abs(end) > 140 && end * far > 0) else { return settle() }
            if far > 0, drag.startLocation.x < 28 || page == 0 { choosing = nil; key(.back); settle() }
            else { turn(to: page + (far < 0 ? 1 : -1)) }
        }
    }
    #endif

    private func key(_ key: MenuKey) {
        if boot != nil { if key == .enter || key == .back { skip() }; return }
        guard !blocked else { return }
        switch place {
        case .home:
            switch key {
            case .up: choose(word: 0)
            case .down: choose(word: 1)
            case .enter: enterWord()
            case .extra: go(.version)
            default: break
            }
        case .version: if key == .back || key == .enter || key == .extra { go(.home) }
        case .browser, .pause: browse(key)
        case .setup: adjust(key)
        }
    }

    private func browse(_ key: MenuKey) {
        let tiles = tiles, count = Self.columnsNow, at = min(tile, tiles.count - 1)
        var next = at
        switch key {
        case .left: next -= 1
        case .right: next += 1
        case .up: next -= count
        case .down:
            next += count
            // A shorter last row still answers: its last tile takes the cursor.
            if next >= tiles.count, at / count < (tiles.count - 1) / count { next = tiles.count - 1 }
        case .enter: if tiles.indices.contains(at) { open(tiles[at]) }; return
        case .back:
            if place == .browser { go(.home) } else { screen.items.first { $0.id == "resume" }?.action?() }
            return
        case .extra: return
        }
        if tiles.indices.contains(next), next != at { tile = next; menuTick() }
    }
    fileprivate static var columnsNow = 1       // how many tiles a row held in the last layout

    private func adjust(_ key: MenuKey) {
        let rows = shown?.rows ?? [], item = rows.indices.contains(row) ? rows[row] : nil
        if let item, let at = choosing {
            switch key {
            case .up, .left: choosing = max(at - 1, 0); menuTick()
            case .down, .right: choosing = min(at + 1, item.choices.count - 1); menuTick()
            case .enter: pick(item, at)
            case .back, .extra: withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { choosing = nil }
            }
            return
        }
        switch key {
        case .up: if row > -1 { row -= 1; menuTick() }
        case .down: if row < rows.count - 1 { row += 1; menuTick() }
        case .left, .right:
            let by = key == .left ? -1 : 1
            if let item, lists(item) { step(item, by) } else if pages.indices.contains(page + by) { turn(to: page + by, row: min(row, 0)) }
        case .enter: if let item { use(item) } else { row = 0 }
        case .extra: turn(to: (page + 1) % max(pages.count, 1))
        case .back: go(screen.menu ? .pause : .home)
        }
    }
}

/// Sizes from the whole screen, and where a camera or home bar leaves room.
private struct PS2Sizes {
    let full: CGSize, safe: EdgeInsets
    let text, side, disc, unit: CGFloat
    var left: CGFloat { side + safe.leading }
    var right: CGFloat { side + safe.trailing }
    var hints: CGFloat { safe.bottom + text * 2.9 }

    init(_ full: CGSize, _ safe: EdgeInsets) {
        self.full = full; self.safe = safe
        let short = min(full.width, full.height)
        text = min(max(16, 11 + short * 0.0135), 25)
        side = max(20, full.width * 0.04)
        disc = min(max(104, short * 0.34), 200)
        unit = min(full.width / 300, max(1.3, short / 480))
    }
    /// The pause menu's few tiles share the width; the Browser fits as many as it can.
    @MainActor func columns(_ few: Int?) -> Int {
        let width = full.width - left - right, least = disc * 1.14
        var count = max(1, Int((width + 8) / (least + 8)))
        if let few { count = full.height >= full.width ? 2 : min(count, max(1, few)) }
        PS2Menu.columnsNow = count
        return count
    }
}

/// What each screen floats in.
struct PS2Ground: View {
    enum Kind { case void, nebula, fog }
    let kind: Kind
    private static let nebula: [(UInt32, CGFloat)] = [(0x57487f, 0), (0x43376c, 0.38), (0x2c2448, 0.72), (0x1c1731, 1)]
    private static let fog: [(UInt32, CGFloat)] = [(0x6b6c65, 0), (0x55564f, 0.24), (0x40413a, 0.5), (0x292821, 0.78), (0x1a1b14, 1)]
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(hex: kind == .void ? 0x010203 : kind == .fog ? 0x1a1b14 : 0x1c1731)))
            guard kind != .void else { return }
            let fog = kind == .fog, w = size.width, h = size.height
            context.translateBy(x: w * (fog ? 0.14 : 0.52), y: h * (fog ? 0.08 : 0.46))
            context.scaleBy(x: w * (fog ? 1.3 : 0.75), y: h * (fog ? 1.25 : 0.65))
            context.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)), with: .radialGradient(
                Gradient(stops: (fog ? Self.fog : Self.nebula).map { .init(color: Color(hex: $0.0), location: $0.1) }),
                center: .zero, startRadius: 0, endRadius: 1))
        }.accessibilityHidden(true)
    }
}

/// The orbit squeezes thin as it moves from one word to the other.
private struct PS2Dash: ViewModifier, Animatable {
    var at: CGFloat
    let step: CGFloat
    nonisolated var animatableData: CGFloat { get { at } set { at = newValue } }
    func body(content: Content) -> some View {
        let thin = sin(.pi * min(max(at, 0), 1))
        content.scaleEffect(x: 1 - 0.55 * thin, y: 1 + 0.45 * thin).offset(y: at * step)
    }
}

/// Dark behind the letters, as the console prints them.
private struct PS2Print: ViewModifier {
    func body(content: Content) -> some View {
        content.shadow(color: .black.opacity(0.75), radius: 0.5, y: 1).shadow(color: .black.opacity(0.35), radius: 1)
    }
}

private struct PS2Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.brightness(configuration.isPressed ? 0.15 : 0)
    }
}
