import Foundation
import GameController
import Network

/// An iPhone as the controller for Apple TV.
///
/// The phone runs the touch controller full screen ("Controller for Apple TV"
/// in the launcher's Controls). It finds the Apple TV with Bonjour and sends
/// the whole pad state over UDP about 120 times a second, and at once when
/// something changes. Every packet has a sequence number, so the TV keeps only
/// the newest and counts the ones that never came. The TV sends each packet
/// back, which gives the phone the round trip.
///
/// On Apple TV each phone becomes a virtual `GCController` with an extended
/// gamepad. Hosts read it with the real ones:
///
/// ```swift
/// PhonePad.prepare()                                  // once, at launch
/// let pad = PhonePad.controllers().compactMap(\.extendedGamepad).first
/// PhonePad.title = game.id                            // the game on screen, nil in menus
/// ```
///
/// A phone is announced with `.GCControllerDidConnect` and removed with
/// `.GCControllerDidDisconnect` after 1.5 s without packets. Its gamepad's
/// `valueChangedHandler` runs on the controller's `handlerQueue` after each
/// change. L2 and R2 carry the analog racing pedals as trigger values.
public enum PhonePad {
    /// The Bonjour type. iOS apps list it in `NSBonjourServices`.
    public static let serviceType = "_nfspad._udp"

    /// Starts listening for phones on Apple TV. On iPhone and iPad, the
    /// `PHONEPAD_SCRIPT` environment variable (seconds) runs the timed test
    /// sender instead of the screen.
    public static func prepare() {
        #if os(tvOS)
        PhonePadReceiver.shared.start()
        #elseif os(iOS)
        let env = ProcessInfo.processInfo.environment
        if let seconds = env["PHONEPAD_SCRIPT"].flatMap(Double.init) {
            // PHONEPAD_HOST and PHONEPAD_PORT skip Bonjour.
            let endpoint = env["PHONEPAD_HOST"].flatMap { host in
                env["PHONEPAD_PORT"].flatMap(NWEndpoint.Port.init).map { NWEndpoint.hostPort(host: .init(host), port: $0) }
            }
            PhonePadScript.run(seconds: seconds, endpoint: endpoint)
        }
        #endif
    }

    /// The real controllers first, then the phones in controller mode.
    public static func controllers() -> [GCController] {
        #if os(tvOS)
        PhonePadReceiver.shared.start()
        return GCController.controllers() + PhonePadReceiver.shared.controllers
        #else
        return GCController.controllers()
        #endif
    }

    /// The game on the TV (module id or serial). Phones switch to its saved
    /// layout and racing buttons. nil in menus.
    public static var title: String? {
        get { PhonePadReceiver.shared.title }
        set { PhonePadReceiver.shared.title = newValue }
    }
}

/// One datagram, little endian. Input is 32 bytes; an echo adds what the TV
/// has seen and the game on screen.
public struct PhonePadPacket: Equatable {
    public enum Kind: UInt8 { case input = 0, echo = 1, bye = 2 }
    static let magic: UInt32 = 0x5053_464E   // "NFSP"
    static let version: UInt8 = 1
    static let inputSize = 32

    public var kind: Kind = .input
    public var seq: UInt32 = 0
    /// The phone's clock in nanoseconds, sent back unchanged in the echo.
    public var sent: UInt64 = 0
    /// libretro order, as `RGPInputHandler` gives them.
    public var buttons: UInt16 = 0
    /// lx, ly, rx, ry. Down and right are positive, as `RGPInputHandler` gives them.
    public var axes: [Int16] = [0, 0, 0, 0]
    /// Pedal pressure, 0–255. 0 with the button held means fully pressed.
    public var l2: UInt8 = 0
    public var r2: UInt8 = 0
    // Echo only.
    public var received: UInt32 = 0
    public var gaps: UInt32 = 0
    public var title: String = ""

    public init(kind: Kind = .input) { self.kind = kind }

    public var encoded: Data {
        var b = [UInt8]()
        b.reserveCapacity(80)
        func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { b.append(contentsOf: $0) } }
        put(Self.magic); b.append(Self.version); b.append(kind.rawValue); put(UInt16(0))
        put(seq); put(sent); put(buttons)
        for i in 0..<4 { put(i < axes.count ? axes[i] : 0) }
        b.append(l2); b.append(r2)
        if kind == .echo {
            put(received); put(gaps)
            let t = Array(title.utf8.prefix(40))
            b.append(UInt8(t.count)); b += t
        }
        return Data(b)
    }

    public init?(_ data: Data) {
        let b = [UInt8](data)
        guard b.count >= Self.inputSize else { return nil }
        func get(_ at: Int, _ n: Int) -> UInt64 { (0..<n).reduce(0) { $0 | UInt64(b[at + $1]) << (8 * $1) } }
        guard UInt32(get(0, 4)) == Self.magic, b[4] == Self.version, let kind = Kind(rawValue: b[5]) else { return nil }
        self.kind = kind
        seq = UInt32(get(8, 4)); sent = get(12, 8); buttons = UInt16(get(20, 2))
        axes = (0..<4).map { Int16(truncatingIfNeeded: get(22 + 2 * $0, 2)) }
        l2 = b[30]; r2 = b[31]
        if kind == .echo, b.count >= 41 {
            received = UInt32(get(32, 4)); gaps = UInt32(get(36, 4))
            let n = min(Int(b[40]), b.count - 41)
            title = String(decoding: b[41..<(41 + n)], as: UTF8.self)
        }
    }
}

/// Low latency datagrams on the local network: voice class (the Wi-Fi
/// voice queue), no cellular, no peer to peer (AWDL adds spikes).
private func padParameters() -> NWParameters {
    let p = NWParameters.udp
    p.serviceClass = .interactiveVoice
    p.prohibitedInterfaceTypes = [.cellular]
    p.includePeerToPeer = false
    return p
}

private func nanos() -> UInt64 { DispatchTime.now().uptimeNanoseconds }

// MARK: - Phone

/// Sends the pad to the first Apple TV it finds. Methods may be called from
/// any thread; `onChange` runs on the main queue.
public final class PhonePadSender {
    public enum State: Equatable { case searching, connecting(String), connected(String) }

    public struct Stats: Equatable {
        public var sent = 0
        public var echoed = 0
        /// Packets with no echo after a second.
        public var lost = 0
        /// Packets the TV saw missing (lost on the way there).
        public var tvGaps = 0
        public var tvReceived = 0
        /// Round trip in milliseconds over the last 2 s.
        public var median = 0.0
        public var p95 = 0.0
        public var max = 0.0
    }

    public var onChange: ((State, Stats, String) -> Void)?
    public private(set) var allTrips: [Double] = []   // every round trip, ms

    private let queue = DispatchQueue(label: "PhonePad.send", qos: .userInteractive)
    private var browser: NWBrowser?
    private var connection: NWConnection?
    private var timer: DispatchSourceTimer?
    private var target: NWEndpoint?
    private var state = State.searching
    private var pad = PhonePadPacket()
    private var lastSend: UInt64 = 0
    private var sentAt = [UInt64](repeating: 0, count: 1024)
    private var echoed = [Bool](repeating: false, count: 1024)
    private var checkedUpTo: UInt32 = 1
    private var recent: [(at: UInt64, ms: Double)] = []
    private var stats = Stats()
    private var title = ""
    private var lastReport: UInt64 = 0
    private var running = false

    public init() {}

    /// nil finds an Apple TV with Bonjour.
    public func start(endpoint: NWEndpoint? = nil) {
        queue.async { [self] in
            guard !running else { return }
            running = true
            target = endpoint
            let timer = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
            timer.schedule(deadline: .now(), repeating: .nanoseconds(8_333_333), leeway: .microseconds(500))
            timer.setEventHandler { [weak self] in self?.tick() }
            timer.resume()
            self.timer = timer
            connect()
        }
    }

    public func stop() {
        queue.sync {
            guard running else { return }
            running = false
            if let connection, case .connected = state {
                var bye = pad; bye.kind = .bye
                connection.send(content: bye.encoded, completion: .idempotent)
            }
            timer?.cancel(); timer = nil
            browser?.cancel(); browser = nil
            connection?.cancel(); connection = nil
        }
    }

    /// Everything the touch controller reports.
    public func update(buttons: UInt16, axes: [Int16]) {
        queue.async { [self] in
            guard pad.buttons != buttons || pad.axes != axes else { return }
            pad.buttons = buttons; pad.axes = axes
            if buttons & (1 << 12) == 0 { pad.l2 = 0 }
            if buttons & (1 << 13) == 0 { pad.r2 = 0 }
            send()
        }
    }

    /// Analog pedals, 0–255.
    public func update(l2: UInt8, r2: UInt8) {
        queue.async { [self] in
            guard pad.l2 != l2 || pad.r2 != r2 else { return }
            pad.l2 = l2; pad.r2 = r2
            send()
        }
    }

    public var snapshot: Stats { queue.sync { stats } }

    private func connect() {
        guard running else { return }
        if let target { open(target); return }
        state = .searching
        report(force: true)
        let browser = NWBrowser(for: .bonjour(type: PhonePad.serviceType, domain: nil), using: padParameters())
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self, self.connection == nil,
                  let first = results.sorted(by: { name($0.endpoint) < name($1.endpoint) }).first else { return }
            self.browser?.cancel(); self.browser = nil
            self.open(first.endpoint)
        }
        browser.start(queue: queue)
        self.browser = browser
    }

    private func open(_ endpoint: NWEndpoint) {
        let connection = NWConnection(to: endpoint, using: padParameters())
        let tv = name(endpoint)
        state = .connecting(tv)
        report(force: true)
        connection.stateUpdateHandler = { [weak self, weak connection] s in
            guard let self, let connection, connection === self.connection else { return }
            switch s {
            case .ready:
                self.state = .connected(tv)
                self.report(force: true)
                self.receive(on: connection)
                self.send()
            case .failed, .cancelled:
                self.connection = nil
                self.queue.asyncAfter(deadline: .now() + 1) { self.connect() }
            default: break
            }
        }
        self.connection = connection
        connection.start(queue: queue)
    }

    private func receive(on connection: NWConnection) {
        connection.receiveMessage { [weak self] data, _, _, error in
            guard let self, error == nil else { return }
            if let data, let echo = PhonePadPacket(data), echo.kind == .echo { self.heard(echo) }
            if connection === self.connection { self.receive(on: connection) }
        }
    }

    private func heard(_ echo: PhonePadPacket) {
        let now = nanos()
        let slot = Int(echo.seq % 1024)
        guard sentAt[slot] == echo.sent, !echoed[slot] else { return }
        echoed[slot] = true
        let ms = Double(now - echo.sent) / 1e6
        allTrips.append(ms)
        recent.append((now, ms))
        stats.echoed += 1
        stats.tvGaps = Int(echo.gaps); stats.tvReceived = Int(echo.received)
        if echo.title != title { title = echo.title; report(force: true) }
    }

    private func tick() {
        if nanos() - lastSend >= 8_000_000 { send() }
        let now = nanos()
        // A packet a second old with no echo is lost.
        while checkedUpTo < pad.seq, now - sentAt[Int(checkedUpTo % 1024)] > 1_000_000_000 {
            if !echoed[Int(checkedUpTo % 1024)] { stats.lost += 1 }
            checkedUpTo += 1
        }
        report(force: false)
    }

    private func send() {
        guard let connection, case .connected = state else { return }
        pad.seq &+= 1
        pad.sent = nanos()
        let slot = Int(pad.seq % 1024)
        sentAt[slot] = pad.sent; echoed[slot] = false
        lastSend = pad.sent
        stats.sent += 1
        connection.send(content: pad.encoded, completion: .idempotent)
    }

    private func report(force: Bool) {
        let now = nanos()
        guard force || now - lastReport > 500_000_000 else { return }
        lastReport = now
        recent.removeAll { now - $0.at > 2_000_000_000 }
        let sorted = recent.map(\.ms).sorted()
        func pick(_ q: Double) -> Double { sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, Int(Double(sorted.count) * q))] }
        stats.median = pick(0.5); stats.p95 = pick(0.95); stats.max = sorted.last ?? 0
        let (state, stats, title) = (self.state, self.stats, self.title)
        if let onChange { DispatchQueue.main.async { onChange(state, stats, title) } }
    }
}

private func name(_ endpoint: NWEndpoint) -> String {
    if case let .service(name, _, _, _) = endpoint { return name }
    return "\(endpoint)"
}

// MARK: - Apple TV

/// Listens for phones and turns each into a virtual `GCController`.
public final class PhonePadReceiver {
    public static let shared = PhonePadReceiver()

    public struct Stats: Equatable {
        public var phones = 0
        public var received = 0
        /// Sequence numbers that never arrived.
        public var gaps = 0
        /// Packets older than one already applied (kept out).
        public var stale = 0
    }

    /// Runs on the receive queue for every input packet (tests and tools).
    public var onPacket: ((PhonePadPacket) -> Void)?
    public var onListening: ((NWEndpoint.Port) -> Void)?
    /// Runs on the receive queue when a phone first sends (its address, for tools).
    public var onPhone: ((NWEndpoint) -> Void)?

    private final class Phone {
        let connection: NWConnection
        let controller = GCController.withExtendedGamepad()
        var last: PhonePadPacket?
        var heard = nanos()
        var received: UInt32 = 0
        var gaps: UInt32 = 0
        var connected = false
        init(_ connection: NWConnection) { self.connection = connection }
    }

    private let queue = DispatchQueue(label: "PhonePad.receive", qos: .userInteractive)
    private let lock = NSLock()
    private var listener: NWListener?
    private var watchdog: DispatchSourceTimer?
    private var phones: [ObjectIdentifier: Phone] = [:]
    private var connected: [GCController] = []
    private var _title: String?
    private var _stats = Stats()

    public init() {}

    public var controllers: [GCController] { lock.withLock { connected } }
    public var stats: Stats { lock.withLock { _stats } }
    public var title: String? {
        get { lock.withLock { _title } }
        set { lock.withLock { _title = newValue } }
    }

    /// `name` nil uses the device's name. Safe to call more than once.
    public func start(name: String? = nil, port: NWEndpoint.Port = .any) {
        queue.async { [self] in
            guard listener == nil, let listener = try? NWListener(using: padParameters(), on: port) else { return }
            listener.service = NWListener.Service(name: name, type: PhonePad.serviceType)
            listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                guard let self, let listener else { return }
                switch state {
                case .ready: if let port = listener.port { self.onListening?(port) }
                case .failed:
                    listener.cancel(); self.listener = nil
                    self.queue.asyncAfter(deadline: .now() + 2) { self.start(name: name, port: port) }
                default: break
                }
            }
            listener.start(queue: queue)
            self.listener = listener
            let watchdog = DispatchSource.makeTimerSource(queue: queue)
            watchdog.schedule(deadline: .now() + 0.5, repeating: 0.5)
            watchdog.setEventHandler { [weak self] in self?.dropSilent() }
            watchdog.resume()
            self.watchdog = watchdog
        }
    }

    private func accept(_ connection: NWConnection) {
        let phone = Phone(connection)
        phones[ObjectIdentifier(connection)] = phone
        onPhone?(connection.endpoint)
        connection.start(queue: queue)
        receive(phone)
    }

    private func receive(_ phone: Phone) {
        phone.connection.receiveMessage { [weak self] data, _, _, error in
            guard let self else { return }
            if let data, let packet = PhonePadPacket(data) { self.handle(packet, from: phone) }
            if error == nil, self.phones[ObjectIdentifier(phone.connection)] != nil { self.receive(phone) }
        }
    }

    private func handle(_ packet: PhonePadPacket, from phone: Phone) {
        phone.heard = nanos()
        if packet.kind == .bye { drop(phone); return }
        guard packet.kind == .input else { return }
        onPacket?(packet)
        phone.received &+= 1
        lock.withLock { _stats.received += 1 }
        let newer = phone.last.map { Int32(bitPattern: packet.seq &- $0.seq) > 0 } ?? true
        if newer {
            if let last = phone.last, packet.seq &- last.seq > 1 {
                phone.gaps &+= packet.seq &- last.seq &- 1
                lock.withLock { _stats.gaps += Int(packet.seq &- last.seq &- 1) }
            }
            let changed = phone.last.map { $0.buttons != packet.buttons || $0.axes != packet.axes || $0.l2 != packet.l2 || $0.r2 != packet.r2 } ?? true
            phone.last = packet
            if changed { apply(packet, to: phone.controller) }
            if !phone.connected { connect(phone) }
        } else {
            lock.withLock { _stats.stale += 1 }
        }
        var echo = packet
        echo.kind = .echo
        echo.received = phone.received
        echo.gaps = phone.gaps
        echo.title = title ?? ""
        phone.connection.send(content: echo.encoded, completion: .idempotent)
    }

    private func connect(_ phone: Phone) {
        phone.connected = true
        let controller = phone.controller
        lock.withLock {
            controller.playerIndex = GCControllerPlayerIndex(rawValue: connected.count) ?? .indexUnset
            connected.append(controller)
            _stats.phones = connected.count
        }
        DispatchQueue.main.async { NotificationCenter.default.post(name: .GCControllerDidConnect, object: controller) }
    }

    private func drop(_ phone: Phone) {
        phones[ObjectIdentifier(phone.connection)] = nil
        phone.connection.cancel()
        guard phone.connected else { return }
        let controller = phone.controller
        apply(PhonePadPacket(), to: controller)
        lock.withLock {
            connected.removeAll { $0 === controller }
            _stats.phones = connected.count
        }
        DispatchQueue.main.async { NotificationCenter.default.post(name: .GCControllerDidDisconnect, object: controller) }
    }

    private func dropSilent() {
        let now = nanos()
        for phone in phones.values where now - phone.heard > 1_500_000_000 { drop(phone) }
    }

    /// PlayStation layout on an extended gamepad: Cross is A, Circle B,
    /// Square X, Triangle Y, Start Menu, Select Options.
    func apply(_ packet: PhonePadPacket, to controller: GCController) {
        guard let g = controller.extendedGamepad else { return }
        let b = packet.buttons
        func on(_ bit: Int) -> Float { b & (1 << bit) != 0 ? 1 : 0 }
        func trigger(_ bit: Int, _ pressure: UInt8) -> Float { on(bit) == 0 ? 0 : pressure > 0 ? Float(pressure) / 255 : 1 }
        func stick(_ v: Int16) -> Float { max(-1, Float(v) / 32767) }
        g.buttonA.setValue(on(0))
        g.buttonX.setValue(on(1))
        g.buttonOptions?.setValue(on(2))
        g.buttonMenu.setValue(on(3))
        g.dpad.setValueForXAxis(on(7) - on(6), yAxis: on(4) - on(5))
        g.buttonB.setValue(on(8))
        g.buttonY.setValue(on(9))
        g.leftShoulder.setValue(on(10))
        g.rightShoulder.setValue(on(11))
        g.leftTrigger.setValue(trigger(12, packet.l2))
        g.rightTrigger.setValue(trigger(13, packet.r2))
        g.leftThumbstickButton?.setValue(on(14))
        g.rightThumbstickButton?.setValue(on(15))
        let a = packet.axes + [0, 0, 0, 0]
        g.leftThumbstick.setValueForXAxis(stick(a[0]), yAxis: -stick(a[1]))
        g.rightThumbstick.setValueForXAxis(stick(a[2]), yAxis: -stick(a[3]))
        if let handler = g.valueChangedHandler {
            controller.handlerQueue.async { handler(g, g.buttonA) }
        }
    }
}

// MARK: - Timed test

/// `PHONEPAD_SCRIPT=30` on a phone: steer, pedal and press for 30 s against
/// the first Apple TV found, then write the numbers to
/// Documents/phonepad-script.json and log them.
enum PhonePadScript {
    static func run(seconds: Double, endpoint: NWEndpoint? = nil, done: ((String) -> Void)? = nil) {
        let sender = PhonePadSender()
        var tv = ""
        var start: Date?
        var last = PhonePadSender.State.searching
        sender.onChange = { state, _, _ in
            last = state
            if case let .connected(name) = state, start == nil { tv = name; start = Date() }
        }
        sender.start(endpoint: endpoint)
        // No TV after 20 s: say how far it got (Local Network permission blocks browsing).
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) {
            guard start == nil else { return }
            let json = "{\"error\": \"no Apple TV\", \"state\": \"\(last)\"}"
            NSLog("PhonePad script: %@", json)
            if let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
                try? json.write(to: documents.appendingPathComponent("phonepad-script.json"), atomically: true, encoding: .utf8)
            }
            done?(json)
        }
        let pattern = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "PhonePad.script", qos: .userInteractive))
        pattern.schedule(deadline: .now(), repeating: .milliseconds(8))
        var t = 0.0
        pattern.setEventHandler {
            guard let begun = start else { return }
            t = Date().timeIntervalSince(begun)
            let steer = Int16(sin(t * 2) * 30000)
            let gas = UInt8(26 + (sin(t * 0.7) + 1) * 114)
            let cross: UInt16 = Int(t * 2) % 2 == 0 ? 1 : 0
            sender.update(buttons: cross | (1 << 13), axes: [steer, 0, 0, 0])
            sender.update(l2: 0, r2: gas)
            guard t >= seconds else { return }
            pattern.cancel()
            DispatchQueue.global().asyncAfter(deadline: .now() + 1.2) {
                let s = sender.snapshot
                let trips = sender.allTrips.sorted()
                sender.stop()
                func q(_ p: Double) -> Double { trips.isEmpty ? 0 : trips[min(trips.count - 1, Int(Double(trips.count) * p))] }
                let result: [String: Any] = [
                    "tv": tv, "seconds": seconds, "sent": s.sent, "echoed": s.echoed,
                    "lost": s.lost, "noEchoYet": s.sent - s.echoed - s.lost, "tvGaps": s.tvGaps, "tvReceived": s.tvReceived,
                    "rttMinMs": trips.first ?? 0, "rttMedianMs": q(0.5), "rttP95Ms": q(0.95),
                    "rttP99Ms": q(0.99), "rttMaxMs": trips.last ?? 0,
                    "over20ms": trips.filter { $0 > 20 }.count, "over50ms": trips.filter { $0 > 50 }.count,
                ]
                let json = (try? JSONSerialization.data(withJSONObject: result, options: [.sortedKeys, .prettyPrinted]))
                    .map { String(decoding: $0, as: UTF8.self) } ?? "{}"
                NSLog("PhonePad script: %@", json)
                if let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
                    try? json.write(to: documents.appendingPathComponent("phonepad-script.json"), atomically: true, encoding: .utf8)
                }
                done?(json)
            }
        }
        pattern.resume()
    }
}
