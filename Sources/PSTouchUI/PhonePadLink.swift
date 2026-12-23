import CoreBluetooth
import Foundation
import GameController
import Network

/// An iPhone as the controller for Apple TV.
///
/// The phone runs the touch controller full screen ("Controller for Apple TV"
/// in the launcher's Controls). It sends the whole pad state about 120 times a
/// second, and at once when something changes, on every link it has
/// (`PhonePad.Link`): Wi-Fi through the router, direct Wi-Fi (AWDL) and
/// Bluetooth LE. Every packet carries the phone's id and a sequence number, so
/// the TV applies the first copy to arrive, drops later copies and older
/// packets, and counts the ones that never came. The TV sends each packet back
/// on the link it came by, which gives the phone the round trip per link.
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

    /// Bluetooth events, for the test harness and the timed test. nil by default.
    public static var trace: ((String) -> Void)?

    /// A way from the phone to the TV.
    public enum Link: String, CaseIterable, Hashable {
        /// UDP through the Wi-Fi router, found with Bonjour.
        case wifi
        /// UDP over direct Wi-Fi between the two devices (AWDL), no router.
        case direct
        /// Bluetooth LE: the phone is a peripheral, the TV a central.
        case bluetooth

        var bit: UInt8 {
            switch self {
            case .wifi: return 1
            case .direct: return 2
            case .bluetooth: return 4
            }
        }

        public var label: String {
            switch self {
            case .wifi: return "Wi-Fi"
            case .direct: return "Direct Wi-Fi"
            case .bluetooth: return "Bluetooth"
            }
        }
    }

    /// The links used when none are given: `PHONEPAD_LINKS` (for example
    /// `wifi,bluetooth`), else Wi-Fi, plus Bluetooth when Info.plist has
    /// NSBluetoothAlwaysUsageDescription.
    public static var defaultLinks: Set<Link> {
        if let list = ProcessInfo.processInfo.environment["PHONEPAD_LINKS"] {
            return Set(list.split(separator: ",").compactMap { Link(rawValue: $0.trimmingCharacters(in: .whitespaces)) })
        }
        return bluetoothDeclared ? [.wifi, .bluetooth] : [.wifi]
    }

    /// The system stops an app that uses Bluetooth without NSBluetoothAlwaysUsageDescription.
    static var bluetoothDeclared: Bool {
        Bundle.main.object(forInfoDictionaryKey: "NSBluetoothAlwaysUsageDescription") != nil
    }

    static let bluetoothService = CBUUID(string: "241BA038-042E-47D0-B551-44AD49280F41")
    /// Phone to TV: inputs, as notifications.
    static let bluetoothInput = CBUUID(string: "6A693961-B381-4149-96EC-D4A72EB47989")
    /// TV to phone: echoes, written without response.
    static let bluetoothEcho = CBUUID(string: "EE6E25B5-3ECF-490E-8059-0B1FD580145F")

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
    /// Random per phone session and the same on every link, so the TV can
    /// merge the links. 0 from phones that send on one link only.
    public var phone: UInt16 = 0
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
        put(Self.magic); b.append(Self.version); b.append(kind.rawValue); put(phone)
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
        phone = UInt16(get(6, 2))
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

/// Low latency datagrams on the local network: voice class (the Wi-Fi voice
/// queue), no cellular. Peer to peer (AWDL) only for the direct link.
private func padParameters(peerToPeer: Bool = false) -> NWParameters {
    let p = NWParameters.udp
    p.serviceClass = .interactiveVoice
    p.prohibitedInterfaceTypes = [.cellular]
    p.includePeerToPeer = peerToPeer
    return p
}

/// AWDL, and the low latency interface that runs over it.
private func isDirect(_ interface: NWInterface) -> Bool {
    interface.name.hasPrefix("awdl") || interface.name.hasPrefix("llw")
}

private func nanos() -> UInt64 { DispatchTime.now().uptimeNanoseconds }

// MARK: - Phone

/// Sends the pad to the first Apple TV it finds, on every link it has.
/// Methods may be called from any thread; `onChange` runs on the main queue.
public final class PhonePadSender {
    public enum State: Equatable { case searching, connecting(String), connected(String) }

    public struct Stats: Equatable {
        public var sent = 0
        /// Packets echoed on at least one link.
        public var echoed = 0
        /// Packets with no echo on any link after a second.
        public var lost = 0
        /// Packets the TV saw missing (lost on the way there).
        public var tvGaps = 0
        public var tvReceived = 0
        /// Round trip in milliseconds over the last 2 s, first echo of each packet.
        public var median = 0.0
        public var p95 = 0.0
        public var max = 0.0
        /// The links up now.
        public var links: Set<PhonePad.Link> = []
    }

    /// One link since start: packets sent on it, echoes back on it, packets
    /// with no echo on it after a second, its round trips in ms (timed test
    /// only), and the interface it used.
    public struct LinkTotals {
        public var sent = 0
        public var echoed = 0
        public var lost = 0
        public var trips: [Double] = []
        public var via = ""
    }

    public var onChange: ((State, Stats, String) -> Void)?
    /// The first round trip of every packet, ms. Timed test only.
    public private(set) var allTrips: [Double] = []
    public let links: Set<PhonePad.Link>
    var keepTrips = false

    private let queue = DispatchQueue(label: "PhonePad.send", qos: .userInteractive)
    private var browsers: [PhonePad.Link: NWBrowser] = [:]
    private var connections: [PhonePad.Link: NWConnection] = [:]
    #if os(iOS)
    private var bluetooth: PhonePadBluetoothPhone?
    #endif
    private var ready: Set<PhonePad.Link> = []
    private var timer: DispatchSourceTimer?
    private var target: NWEndpoint?
    private var tvName = ""
    private var pad = PhonePadPacket()
    private var lastSend: UInt64 = 0
    private var lastBluetooth: UInt64 = 0
    /// Bluetooth carries a notification per connection event or so; sent at
    /// 120 Hz, they queue (iPad, 3 Dec: 41 % lost, median 151 ms late). Every
    /// 30 ms: none lost, and with Wi-Fi the TV's input is over 50 ms old
    /// 1.7–2.8 % of the time instead of 6.6–8.6 %. `PHONEPAD_BT_MS` overrides.
    private let bluetoothGap: UInt64
    private var sentAt = [UInt64](repeating: 0, count: 1024)
    private var sentOn = [UInt8](repeating: 0, count: 1024)
    private var echoedOn = [UInt8](repeating: 0, count: 1024)
    private var checkedUpTo: UInt32 = 1
    private var recent: [(at: UInt64, ms: Double)] = []
    private var stats = Stats()
    private var totals: [PhonePad.Link: LinkTotals] = [:]
    private var title = ""
    private var lastReport: UInt64 = 0
    private var running = false

    /// nil uses `PhonePad.defaultLinks`.
    public init(links: Set<PhonePad.Link>? = nil) {
        self.links = links ?? PhonePad.defaultLinks
        bluetoothGap = UInt64((ProcessInfo.processInfo.environment["PHONEPAD_BT_MS"].flatMap(Double.init) ?? 30) * 1_000_000)
        pad.phone = UInt16.random(in: 1...UInt16.max)
    }

    /// nil finds an Apple TV with Bonjour. An endpoint is used for both Wi-Fi links.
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
            report(force: true)
            for link in PhonePad.Link.allCases where links.contains(link) { connect(link) }
        }
    }

    public func stop() {
        queue.sync {
            guard running else { return }
            running = false
            var bye = pad
            bye.kind = .bye
            let data = bye.encoded
            for link in ready { transmit(data, on: link) }
            ready = []
            timer?.cancel(); timer = nil
            browsers.values.forEach { $0.cancel() }; browsers = [:]
            connections.values.forEach { $0.cancel() }; connections = [:]
            #if os(iOS)
            bluetooth?.stop(); bluetooth = nil
            #endif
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
    public var linkTotals: [PhonePad.Link: LinkTotals] { queue.sync { totals } }

    private var state: State {
        if !ready.isEmpty { return .connected(tvName.isEmpty ? "Apple TV" : tvName) }
        if !connections.isEmpty { return .connecting(tvName) }
        return .searching
    }

    private func connect(_ link: PhonePad.Link) {
        guard running else { return }
        switch link {
        case .bluetooth:
            #if os(iOS)
            guard PhonePad.bluetoothDeclared, bluetooth == nil else { return }
            let phone = PhonePadBluetoothPhone(queue: queue)
            phone.onReady = { [weak self] up, longest in
                guard let self else { return }
                self.totals[.bluetooth, default: LinkTotals()].via = "notify up to \(longest) bytes"
                self.linkChanged(.bluetooth, up: up)
            }
            phone.onEcho = { [weak self] data in
                if let echo = PhonePadPacket(data), echo.kind == .echo { self?.heard(echo, on: .bluetooth) }
            }
            bluetooth = phone
            #endif
        case .wifi, .direct:
            if let target { open(target, link: link, interface: nil); return }
            let browser = NWBrowser(for: .bonjour(type: PhonePad.serviceType, domain: nil), using: padParameters(peerToPeer: link == .direct))
            browser.browseResultsChangedHandler = { [weak self] results, _ in
                guard let self, self.connections[link] == nil else { return }
                // Direct needs the TV seen over AWDL; the router path takes any.
                let found = results.compactMap { result -> (endpoint: NWEndpoint, interface: NWInterface?)? in
                    guard link == .direct else { return (result.endpoint, nil) }
                    return result.interfaces.first(where: isDirect).map { (result.endpoint, $0) }
                }.sorted { name($0.endpoint) < name($1.endpoint) }
                guard let first = found.first else { return }
                self.browsers[link]?.cancel(); self.browsers[link] = nil
                self.open(first.endpoint, link: link, interface: first.interface)
            }
            browser.start(queue: queue)
            browsers[link] = browser
        }
    }

    private func open(_ endpoint: NWEndpoint, link: PhonePad.Link, interface: NWInterface?) {
        let parameters = padParameters(peerToPeer: link == .direct)
        if let interface { parameters.requiredInterface = interface }
        let connection = NWConnection(to: endpoint, using: parameters)
        tvName = name(endpoint)
        connections[link] = connection
        report(force: true)
        connection.stateUpdateHandler = { [weak self, weak connection] s in
            guard let self, let connection, connection === self.connections[link] else { return }
            switch s {
            case .ready:
                self.totals[link, default: LinkTotals()].via = connection.currentPath?.availableInterfaces.map(\.name).joined(separator: ",") ?? ""
                self.receive(on: connection, link: link)
                self.linkChanged(link, up: true)
            case .failed, .cancelled:
                self.connections[link] = nil
                self.linkChanged(link, up: false)
                self.queue.asyncAfter(deadline: .now() + 1) { self.connect(link) }
            default: break
            }
        }
        connection.start(queue: queue)
    }

    private func linkChanged(_ link: PhonePad.Link, up: Bool) {
        guard running else { return }
        if up { ready.insert(link) } else { ready.remove(link) }
        stats.links = ready
        report(force: true)
        if up { send() }
    }

    private func receive(on connection: NWConnection, link: PhonePad.Link) {
        connection.receiveMessage { [weak self] data, _, _, error in
            guard let self, error == nil else { return }
            if let data, let echo = PhonePadPacket(data), echo.kind == .echo { self.heard(echo, on: link) }
            if connection === self.connections[link] { self.receive(on: connection, link: link) }
        }
    }

    private func heard(_ echo: PhonePadPacket, on link: PhonePad.Link) {
        let now = nanos()
        let slot = Int(echo.seq % 1024)
        guard echo.phone == pad.phone, sentAt[slot] == echo.sent, echoedOn[slot] & link.bit == 0 else { return }
        let first = echoedOn[slot] == 0
        echoedOn[slot] |= link.bit
        let ms = Double(now - echo.sent) / 1e6
        totals[link, default: LinkTotals()].echoed += 1
        if keepTrips { totals[link, default: LinkTotals()].trips.append(ms) }
        stats.tvGaps = Int(echo.gaps); stats.tvReceived = Int(echo.received)
        if echo.title != title { title = echo.title; report(force: true) }
        guard first else { return }
        if keepTrips { allTrips.append(ms) }
        recent.append((now, ms))
        stats.echoed += 1
    }

    private func tick() {
        if nanos() - lastSend >= 8_000_000 { send() }
        let now = nanos()
        // A packet a second old with no echo is lost, on each link it went by.
        while checkedUpTo < pad.seq, now - sentAt[Int(checkedUpTo % 1024)] > 1_000_000_000 {
            let slot = Int(checkedUpTo % 1024)
            if echoedOn[slot] == 0 { stats.lost += 1 }
            for link in PhonePad.Link.allCases where sentOn[slot] & link.bit != 0 && echoedOn[slot] & link.bit == 0 {
                totals[link, default: LinkTotals()].lost += 1
            }
            checkedUpTo += 1
        }
        report(force: false)
    }

    private func send() {
        let now = nanos()
        var links = ready
        if links.contains(.bluetooth), now &- lastBluetooth < bluetoothGap { links.remove(.bluetooth) }
        guard !links.isEmpty else { return }
        if links.contains(.bluetooth) { lastBluetooth = now }
        pad.seq &+= 1
        pad.sent = now
        let slot = Int(pad.seq % 1024)
        sentAt[slot] = pad.sent
        echoedOn[slot] = 0
        sentOn[slot] = links.reduce(0) { $0 | $1.bit }
        lastSend = pad.sent
        stats.sent += 1
        let data = pad.encoded
        for link in links {
            totals[link, default: LinkTotals()].sent += 1
            transmit(data, on: link)
        }
    }

    private func transmit(_ data: Data, on link: PhonePad.Link) {
        if link == .bluetooth {
            #if os(iOS)
            bluetooth?.send(data)
            #endif
        } else {
            connections[link]?.send(content: data, completion: .idempotent)
        }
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

#if os(iOS)
/// The phone's side of the Bluetooth link: a peripheral with one service.
/// Inputs go out as notifications; the TV writes the echoes back.
private final class PhonePadBluetoothPhone: NSObject, CBPeripheralManagerDelegate {
    /// A TV subscribed (true) or the last one left; the longest notification it takes.
    var onReady: ((Bool, Int) -> Void)?
    var onEcho: ((Data) -> Void)?
    private var manager: CBPeripheralManager?
    private let input = CBMutableCharacteristic(type: PhonePad.bluetoothInput, properties: [.notify], value: nil, permissions: [.readable])
    private let echo = CBMutableCharacteristic(type: PhonePad.bluetoothEcho, properties: [.writeWithoutResponse], value: nil, permissions: [.writeable])
    private var subscribers: [CBCentral] = []
    private var pending: Data?

    init(queue: DispatchQueue) {
        super.init()
        manager = CBPeripheralManager(delegate: self, queue: queue, options: [CBPeripheralManagerOptionShowPowerAlertKey: false])
    }

    func peripheralManagerDidUpdateState(_ manager: CBPeripheralManager) {
        PhonePad.trace?("phone bluetooth state \(manager.state.rawValue) auth \(CBPeripheralManager.authorization.rawValue)")
        guard manager.state == .poweredOn else {
            if !subscribers.isEmpty { subscribers = []; onReady?(false, 0) }
            return
        }
        let service = CBMutableService(type: PhonePad.bluetoothService, primary: true)
        service.characteristics = [input, echo]
        manager.removeAllServices()
        manager.add(service)
    }

    func peripheralManager(_ manager: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        if let error { PhonePad.trace?("phone bluetooth add service: \(error.localizedDescription)") } else { advertise() }
    }

    func peripheralManagerDidStartAdvertising(_ manager: CBPeripheralManager, error: Error?) {
        PhonePad.trace?("phone bluetooth advertising " + (error?.localizedDescription ?? "ok"))
    }

    private func advertise() {
        guard let manager, manager.state == .poweredOn, !manager.isAdvertising else { return }
        manager.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [PhonePad.bluetoothService],
                                  CBAdvertisementDataLocalNameKey: "NFS Pad"])
    }

    func peripheralManager(_ manager: CBPeripheralManager, central: CBCentral, didSubscribeTo characteristic: CBCharacteristic) {
        // The shortest connection interval the system allows.
        PhonePad.trace?("phone bluetooth subscribed, notify up to \(central.maximumUpdateValueLength) bytes")
        manager.setDesiredConnectionLatency(.low, for: central)
        if !subscribers.contains(where: { $0 === central }) { subscribers.append(central) }
        manager.stopAdvertising()
        onReady?(true, central.maximumUpdateValueLength)
    }

    func peripheralManager(_ manager: CBPeripheralManager, central: CBCentral, didUnsubscribeFrom characteristic: CBCharacteristic) {
        PhonePad.trace?("phone bluetooth unsubscribed")
        subscribers.removeAll { $0 === central }
        guard subscribers.isEmpty else { return }
        onReady?(false, 0)
        advertise()
    }

    /// Notifies the TV. While the system's queue is full only the newest waits.
    func send(_ data: Data) {
        guard let manager, !subscribers.isEmpty else { return }
        pending = manager.updateValue(data, for: input, onSubscribedCentrals: nil) ? nil : data
    }

    func peripheralManagerIsReady(toUpdateSubscribers manager: CBPeripheralManager) {
        if let data = pending { send(data) }
    }

    func peripheralManager(_ manager: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        for request in requests where request.characteristic.uuid == PhonePad.bluetoothEcho {
            if let value = request.value { onEcho?(value) }
        }
    }

    func stop() {
        manager?.stopAdvertising()
        manager?.removeAllServices()
        manager?.delegate = nil
        manager = nil
        subscribers = []
    }
}
#endif

/// The TV's side of the Bluetooth link: finds a phone advertising the
/// service, subscribes to its inputs and writes the echoes back. Scanning
/// shares the radio with the link, so it stops while a phone is connected.
private final class PhonePadBluetoothTV: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    var onPacket: ((Data, CBPeripheral) -> Void)?
    var onGone: ((CBPeripheral) -> Void)?
    private var manager: CBCentralManager?
    private var phones: [UUID: CBPeripheral] = [:]
    private var echoes: [UUID: CBCharacteristic] = [:]

    init(queue: DispatchQueue) {
        super.init()
        manager = CBCentralManager(delegate: self, queue: queue, options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        PhonePad.trace?("tv bluetooth state \(central.state.rawValue) auth \(CBCentralManager.authorization.rawValue)")
        if central.state == .poweredOn { scan() }
    }

    private func scan() {
        guard let manager, manager.state == .poweredOn, phones.isEmpty, !manager.isScanning else { return }
        manager.scanForPeripherals(withServices: [PhonePad.bluetoothService])
        PhonePad.trace?("tv bluetooth scanning")
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi: NSNumber) {
        guard phones[peripheral.identifier] == nil else { return }
        PhonePad.trace?("tv bluetooth found \(advertisementData[CBAdvertisementDataLocalNameKey] ?? peripheral.identifier) rssi \(rssi)")
        phones[peripheral.identifier] = peripheral
        central.stopScan()
        peripheral.delegate = self
        central.connect(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        PhonePad.trace?("tv bluetooth connected")
        peripheral.discoverServices([PhonePad.bluetoothService])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) { gone(peripheral, error) }
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) { gone(peripheral, error) }

    private func gone(_ peripheral: CBPeripheral, _ error: Error? = nil) {
        PhonePad.trace?("tv bluetooth gone " + (error?.localizedDescription ?? ""))
        phones[peripheral.identifier] = nil
        echoes[peripheral.identifier] = nil
        onGone?(peripheral)
        scan()
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let service = peripheral.services?.first(where: { $0.uuid == PhonePad.bluetoothService }) else { cancel(peripheral); return }
        peripheral.discoverCharacteristics([PhonePad.bluetoothInput, PhonePad.bluetoothEcho], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for characteristic in service.characteristics ?? [] {
            if characteristic.uuid == PhonePad.bluetoothInput { peripheral.setNotifyValue(true, for: characteristic) }
            if characteristic.uuid == PhonePad.bluetoothEcho { echoes[peripheral.identifier] = characteristic }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        PhonePad.trace?("tv bluetooth notify \(characteristic.isNotifying) " + (error?.localizedDescription ?? ""))
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.uuid == PhonePad.bluetoothInput, let value = characteristic.value else { return }
        onPacket?(value, peripheral)
    }

    func send(_ data: Data, to peripheral: CBPeripheral) {
        guard let echo = echoes[peripheral.identifier], peripheral.canSendWriteWithoutResponse,
              data.count <= peripheral.maximumWriteValueLength(for: .withoutResponse) else { return }
        peripheral.writeValue(data, for: echo, type: .withoutResponse)
    }

    func cancel(_ peripheral: CBPeripheral) { manager?.cancelPeripheralConnection(peripheral) }
}

// MARK: - Apple TV

/// Listens for phones on every link and turns each phone into a virtual `GCController`.
public final class PhonePadReceiver {
    public static let shared = PhonePadReceiver()

    public struct Stats: Equatable {
        public var phones = 0
        /// Inputs that arrived, one per sequence number.
        public var received = 0
        /// Sequence numbers that have not arrived on any link.
        public var gaps = 0
        /// First arrivals older than one already applied (kept out).
        public var stale = 0
        /// Later copies of an input that came first by another link.
        public var duplicates = 0
    }

    /// Runs on the receive queue for every input that arrives, with its link
    /// and whether a copy came earlier (tests and tools).
    public var onPacket: ((PhonePadPacket, PhonePad.Link, Bool) -> Void)?
    public var onListening: ((NWEndpoint.Port) -> Void)?
    /// Runs on the receive queue when a link from a phone opens: its address
    /// (or Bluetooth id) and the link (tools).
    public var onPhone: ((String, PhonePad.Link) -> Void)?

    private final class Phone {
        let key: AnyHashable
        let controller = GCController.withExtendedGamepad()
        var last: PhonePadPacket?
        /// Recent first arrivals by seq % 256, to tell a late copy from a stale packet.
        var seen = [UInt32](repeating: 0, count: 256)
        var heard = nanos()
        var received: UInt32 = 0
        var gaps: UInt32 = 0
        var connected = false
        init(_ key: AnyHashable) { self.key = key }
    }

    /// One way a phone reaches this TV: a UDP flow or a Bluetooth connection.
    private final class Route {
        let link: PhonePad.Link
        let send: (Data) -> Void
        let close: () -> Void
        var phone: AnyHashable?
        var heard = nanos()
        init(_ link: PhonePad.Link, send: @escaping (Data) -> Void, close: @escaping () -> Void) {
            self.link = link; self.send = send; self.close = close
        }
    }

    private let queue = DispatchQueue(label: "PhonePad.receive", qos: .userInteractive)
    private let lock = NSLock()
    private var started = false
    private var listener: NWListener?
    private var bluetooth: PhonePadBluetoothTV?
    private var watchdog: DispatchSourceTimer?
    private var routes: [ObjectIdentifier: Route] = [:]
    private var phones: [AnyHashable: Phone] = [:]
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

    /// `name` nil uses the device's name; `links` nil uses `PhonePad.defaultLinks`.
    /// Safe to call more than once.
    public func start(name: String? = nil, port: NWEndpoint.Port = .any, links: Set<PhonePad.Link>? = nil) {
        queue.async { [self] in
            guard !started else { return }
            started = true
            let links = links ?? PhonePad.defaultLinks
            if links.contains(.wifi) || links.contains(.direct) { listen(name: name, port: port, peerToPeer: links.contains(.direct)) }
            if links.contains(.bluetooth), PhonePad.bluetoothDeclared { startBluetooth() }
            let watchdog = DispatchSource.makeTimerSource(queue: queue)
            watchdog.schedule(deadline: .now() + 0.5, repeating: 0.5)
            watchdog.setEventHandler { [weak self] in self?.dropSilent() }
            watchdog.resume()
            self.watchdog = watchdog
        }
    }

    private func listen(name: String?, port: NWEndpoint.Port, peerToPeer: Bool) {
        guard let listener = try? NWListener(using: padParameters(peerToPeer: peerToPeer), on: port) else {
            queue.asyncAfter(deadline: .now() + 2) { self.listen(name: name, port: port, peerToPeer: peerToPeer) }
            return
        }
        listener.service = NWListener.Service(name: name, type: PhonePad.serviceType)
        listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            guard let self, let listener else { return }
            switch state {
            case .ready: if let port = listener.port { self.onListening?(port) }
            case .failed:
                listener.cancel(); self.listener = nil
                self.queue.asyncAfter(deadline: .now() + 2) { self.listen(name: name, port: port, peerToPeer: peerToPeer) }
            default: break
            }
        }
        listener.start(queue: queue)
        self.listener = listener
    }

    private func accept(_ connection: NWConnection) {
        let id = ObjectIdentifier(connection)
        let route = Route(link(of: connection.endpoint),
                          send: { [weak connection] in connection?.send(content: $0, completion: .idempotent) },
                          close: { connection.cancel() })
        routes[id] = route
        onPhone?("\(connection.endpoint)", route.link)
        connection.start(queue: queue)
        receive(connection, route: route, id: id)
    }

    private func receive(_ connection: NWConnection, route: Route, id: ObjectIdentifier) {
        connection.receiveMessage { [weak self] data, _, _, error in
            guard let self else { return }
            if let data, let packet = PhonePadPacket(data) { self.handle(packet, via: route, id: id) }
            if error == nil, self.routes[id] === route { self.receive(connection, route: route, id: id) }
        }
    }

    private func startBluetooth() {
        let central = PhonePadBluetoothTV(queue: queue)
        central.onPacket = { [weak self, weak central] data, peripheral in
            guard let self, let packet = PhonePadPacket(data) else { return }
            let id = ObjectIdentifier(peripheral)
            let route: Route
            if let known = self.routes[id] {
                route = known
            } else {
                route = Route(.bluetooth,
                              send: { [weak central, weak peripheral] data in if let peripheral { central?.send(data, to: peripheral) } },
                              close: { [weak central, weak peripheral] in if let peripheral { central?.cancel(peripheral) } })
                self.routes[id] = route
                self.onPhone?("bluetooth \(peripheral.identifier)", .bluetooth)
            }
            self.handle(packet, via: route, id: id)
        }
        central.onGone = { [weak self] peripheral in self?.routes[ObjectIdentifier(peripheral)] = nil }
        bluetooth = central
    }

    private func handle(_ packet: PhonePadPacket, via route: Route, id: ObjectIdentifier) {
        let now = nanos()
        route.heard = now
        // Phones that send on one link only (id 0) are one phone per route.
        let key = packet.phone != 0 ? AnyHashable(packet.phone) : AnyHashable(id)
        if packet.kind == .bye { if let phone = phones[key] { drop(phone) }; return }
        guard packet.kind == .input else { return }
        let phone: Phone
        if let known = phones[key] { phone = known } else { phone = Phone(key); phones[key] = phone }
        route.phone = key
        phone.heard = now
        let ahead = phone.last.map { Int32(bitPattern: packet.seq &- $0.seq) } ?? 1
        let slot = Int(packet.seq % 256)
        let duplicate = ahead == 0 || (ahead < 0 && phone.seen[slot] == packet.seq)
        onPacket?(packet, route.link, duplicate)
        if duplicate {
            lock.withLock { _stats.duplicates += 1 }
        } else {
            phone.seen[slot] = packet.seq
            phone.received &+= 1
            lock.withLock { _stats.received += 1 }
            if ahead > 0 {
                if ahead > 1 {
                    phone.gaps &+= UInt32(ahead - 1)
                    lock.withLock { _stats.gaps += Int(ahead - 1) }
                }
                let changed = phone.last.map { $0.buttons != packet.buttons || $0.axes != packet.axes || $0.l2 != packet.l2 || $0.r2 != packet.r2 } ?? true
                phone.last = packet
                if changed { apply(packet, to: phone.controller) }
                if !phone.connected { connect(phone) }
            } else {
                // Skipped over earlier, so no longer a gap; too old to apply.
                if phone.gaps > 0 { phone.gaps -= 1 }
                lock.withLock { _stats.stale += 1; _stats.gaps = max(0, _stats.gaps - 1) }
            }
        }
        var echo = packet
        echo.kind = .echo
        echo.received = phone.received
        echo.gaps = phone.gaps
        echo.title = title ?? ""
        route.send(echo.encoded)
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
        phones[phone.key] = nil
        for (id, route) in routes where route.phone == phone.key {
            routes[id] = nil
            route.close()
        }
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
        for (id, route) in routes where now - route.heard > 1_500_000_000 {
            routes[id] = nil
            route.close()
        }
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

/// Direct when the phone's address is on AWDL.
private func link(of endpoint: NWEndpoint) -> PhonePad.Link {
    guard case let .hostPort(host, _) = endpoint else { return .wifi }
    let interface: NWInterface?
    switch host {
    case .ipv4(let address): interface = address.interface
    case .ipv6(let address): interface = address.interface
    default: interface = nil
    }
    return interface.map(isDirect) == true ? .direct : .wifi
}

// MARK: - Timed test

/// `PHONEPAD_SCRIPT=30` on a phone: steer, pedal and press for 30 s against
/// the first Apple TV found, then write the numbers to
/// Documents/phonepad-script.json and log them. `PHONEPAD_LINKS` picks the
/// links; the test starts when all are up, or 5 s after the first.
enum PhonePadScript {
    static func run(seconds: Double, endpoint: NWEndpoint? = nil, links: Set<PhonePad.Link>? = nil, done: ((String) -> Void)? = nil) {
        let lock = NSLock()
        var trace: [String] = []
        let began = Date()
        PhonePad.trace = { line in lock.withLock { trace.append(String(format: "%.1fs ", Date().timeIntervalSince(began)) + line) } }
        let sender = PhonePadSender(links: links)
        sender.keepTrips = true
        var tv = ""
        var firstUp: Date?
        var start: Date?
        var last = PhonePadSender.State.searching
        sender.onChange = { state, stats, _ in
            lock.withLock {
                last = state
                guard case let .connected(name) = state, start == nil else { return }
                tv = name
                if firstUp == nil { firstUp = Date() }
                if stats.links.isSuperset(of: sender.links) { start = Date() }
            }
        }
        sender.start(endpoint: endpoint)
        // No TV after 30 s: say how far it got (Local Network or Bluetooth permission blocks it).
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) {
            guard lock.withLock({ firstUp == nil }) else { return }
            let failed: [String: Any] = lock.withLock { ["error": "no Apple TV", "state": "\(last)", "trace": trace] }
            let json = (try? JSONSerialization.data(withJSONObject: failed, options: [.sortedKeys, .prettyPrinted]))
                .map { String(decoding: $0, as: UTF8.self) } ?? "{}"
            write(json)
            done?(json)
        }
        let pattern = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "PhonePad.script", qos: .userInteractive))
        pattern.schedule(deadline: .now(), repeating: .milliseconds(8))
        pattern.setEventHandler {
            let begun: Date? = lock.withLock {
                if start == nil, let firstUp, Date().timeIntervalSince(firstUp) > 5 { start = Date() }
                return start
            }
            guard let begun else { return }
            let t = Date().timeIntervalSince(begun)
            let steer = Int16(sin(t * 2) * 30000)
            let gas = UInt8(26 + (sin(t * 0.7) + 1) * 114)
            let cross: UInt16 = Int(t * 2) % 2 == 0 ? 1 : 0
            sender.update(buttons: cross | (1 << 13), axes: [steer, 0, 0, 0])
            sender.update(l2: 0, r2: gas)
            guard t >= seconds else { return }
            pattern.cancel()
            DispatchQueue.global().asyncAfter(deadline: .now() + 1.2) {
                let s = sender.snapshot
                let totals = sender.linkTotals
                let trips = sender.allTrips.sorted()
                sender.stop()
                var result = summary(trips)
                result.merge(["tv": lock.withLock { tv }, "seconds": seconds, "sent": s.sent, "echoed": s.echoed,
                              "lost": s.lost, "noEchoYet": s.sent - s.echoed - s.lost, "tvGaps": s.tvGaps, "tvReceived": s.tvReceived,
                              "asked": sender.links.map(\.rawValue).sorted(), "trace": lock.withLock { trace }]) { $1 }
                result["links"] = Dictionary(uniqueKeysWithValues: totals.map { link, t in
                    (link.rawValue, summary(t.trips.sorted()).merging(["sent": t.sent, "echoed": t.echoed, "lost": t.lost, "via": t.via]) { $1 })
                })
                let json = (try? JSONSerialization.data(withJSONObject: result, options: [.sortedKeys, .prettyPrinted]))
                    .map { String(decoding: $0, as: UTF8.self) } ?? "{}"
                write(json)
                done?(json)
            }
        }
        pattern.resume()
    }

    /// Round trips, sorted, in ms.
    private static func summary(_ trips: [Double]) -> [String: Any] {
        func q(_ p: Double) -> Double { trips.isEmpty ? 0 : trips[min(trips.count - 1, Int(Double(trips.count) * p))] }
        return ["rttMinMs": trips.first ?? 0, "rttMedianMs": q(0.5), "rttP95Ms": q(0.95), "rttP99Ms": q(0.99),
                "rttMaxMs": trips.last ?? 0, "over20ms": trips.filter { $0 > 20 }.count, "over50ms": trips.filter { $0 > 50 }.count]
    }

    private static func write(_ json: String) {
        NSLog("PhonePad script: %@", json)
        if let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            try? json.write(to: documents.appendingPathComponent("phonepad-script.json"), atomically: true, encoding: .utf8)
        }
    }
}
