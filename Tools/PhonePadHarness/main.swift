// Checks and measures the phone controller link without a game.
//
//   swiftc -O -parse-as-library Tools/PhonePadHarness/main.swift Sources/RecompGamepadUI/PhonePadLink.swift -o phonepad
//   ./phonepad check                 packet and gamepad mapping
//   ./phonepad loopback 10           phone and TV in one process, two links over 127.0.0.1
//   ./phonepad receive 60 [name]     a TV: listen on every link (PHONEPAD_LINKS), print what arrives per link
//   ./phonepad send 30 [host port]   a phone: the timed test against a TV
//
// Build it for the tvOS Simulator (-target arm64-apple-tvos17.0-simulator
// -sdk $(xcrun --sdk appletvsimulator --show-sdk-path)) and run it with
// `xcrun simctl spawn <tv> ./phonepad receive 60`. The simulator has no Bluetooth.
// For Bluetooth on a Mac, run it from an app bundle whose Info.plist has
// NSBluetoothAlwaysUsageDescription (Tools/PhonePadHarness/make-app.sh).
import Foundation
import GameController
import Network

@main
enum Harness {
    static func main() {
        let args = CommandLine.arguments.dropFirst()
        let seconds = args.dropFirst().first.flatMap(Double.init) ?? 10
        switch args.first {
        case "check": check()
        case "loopback": loopback(seconds)
        case "receive": receive(seconds, name: args.dropFirst(2).first)
        case "send":
            let rest = Array(args.dropFirst(2))
            let endpoint = rest.count == 2 ? NWEndpoint.hostPort(host: .init(rest[0]), port: .init(rest[1])!) : nil
            PhonePadScript.run(seconds: seconds, endpoint: endpoint) { print($0); exit(0) }
            dispatchMain()
        default:
            print("usage: phonepad check | loopback S | receive S [name] | send S [host port]"); exit(2)
        }
    }

    static func expect(_ ok: Bool, _ what: String) {
        print(ok ? "ok   " : "FAIL ", what)
        if !ok { failed = true }
    }
    static var failed = false

    static func check() {
        var p = PhonePadPacket()
        p.phone = 0xBEEF; p.seq = 0xFFFF_FFF0; p.sent = 123_456_789_012; p.buttons = 0b1010_0000_1000_0001
        p.axes = [-32768, 32767, -1, 12345]; p.l2 = 0; p.r2 = 200
        expect(p.encoded.count == 32, "input is 32 bytes")
        expect(PhonePadPacket(p.encoded) == p, "input round trip")
        var e = p; e.kind = .echo; e.received = 77; e.gaps = 3; e.title = "SLUS-00031"
        expect(PhonePadPacket(e.encoded) == e, "echo round trip with title")
        var bad = p.encoded; bad[0] = 0
        expect(PhonePadPacket(bad) == nil, "wrong magic is ignored")
        expect(PhonePadPacket(p.encoded.prefix(20)) == nil, "short packet is ignored")

        let c = GCController.withExtendedGamepad()
        let g = c.extendedGamepad!
        var input = PhonePadPacket()
        input.buttons = 1 << 0 | 1 << 4 | 1 << 7 | 1 << 9 | 1 << 13 | 1 << 12 | 1 << 3
        input.axes = [16384, -32767, 0, 32767]; input.r2 = 128; input.l2 = 0
        PhonePadReceiver().apply(input, to: c)
        expect(g.buttonA.isPressed && !g.buttonB.isPressed && g.buttonY.isPressed && !g.buttonX.isPressed, "Cross is A, Triangle is Y")
        expect(g.buttonMenu.isPressed, "Start is Menu")
        expect(g.dpad.up.isPressed && g.dpad.right.isPressed && !g.dpad.down.isPressed && !g.dpad.left.isPressed, "D-pad up and right")
        expect(abs(g.rightTrigger.value - 128.0 / 255) < 0.01, "R2 carries pedal pressure (\(g.rightTrigger.value))")
        expect(g.leftTrigger.value == 1, "L2 held with no pressure is full")
        expect(abs(g.leftThumbstick.xAxis.value - 0.5) < 0.01 && g.leftThumbstick.yAxis.value > 0.99, "left stick right and up")
        expect(g.rightThumbstick.yAxis.value < -0.99, "right stick down")
        PhonePadReceiver().apply(PhonePadPacket(), to: c)
        expect(!g.buttonA.isPressed && g.rightTrigger.value == 0 && g.leftThumbstick.xAxis.value == 0, "empty packet releases everything")
        exit(failed ? 1 : 0)
    }

    static func receive(_ seconds: Double, name: String?) {
        PhonePad.trace = { print($0); fflush(stdout) }
        let tv = PhonePadReceiver()
        tv.title = "SLUS-00031"
        // Every copy that arrives: its link, seq, the phone's send clock, arrival, and whether a copy came first.
        var arrivals: [(link: PhonePad.Link, seq: UInt32, sent: UInt64, at: UInt64, dup: Bool)] = []
        var held = PhonePadPacket()
        let dump = ProcessInfo.processInfo.environment["PHONEPAD_DUMP"] != nil   // one line per copy: pkt,link,seq,sent,arrived,dup
        tv.onPhone = { address, link in print("phone at \(address) via \(link.rawValue)"); fflush(stdout) }
        tv.onPacket = { p, link, dup in
            let now = DispatchTime.now().uptimeNanoseconds
            if !dup, (p.buttons, p.l2, p.r2, p.axes) != (held.buttons, held.l2, held.r2, held.axes) {
                held = p
                print(String(format: "input buttons=0x%04x l2=%d r2=%d sticks=%@", p.buttons, p.l2, p.r2, p.axes.map(String.init).joined(separator: ",")))
                fflush(stdout)
            }
            arrivals.append((link, p.seq, p.sent, now, dup))
            if dump { print("pkt,\(link.rawValue),\(p.seq),\(p.sent),\(now),\(dup ? 1 : 0)") }
        }
        // PHONEPAD_LINKS picks the TV's links; all of them by default.
        let links = ProcessInfo.processInfo.environment["PHONEPAD_LINKS"] == nil ? Set(PhonePad.Link.allCases) : PhonePad.defaultLinks
        tv.onListening = { print("listening on port \($0) as \(name ?? "this device"), links \(links.map(\.rawValue).sorted().joined(separator: ","))"); fflush(stdout) }
        tv.start(name: name, links: links)
        var connected = 0
        NotificationCenter.default.addObserver(forName: .GCControllerDidConnect, object: nil, queue: nil) { _ in connected += 1; print("phone connected") }
        NotificationCenter.default.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: nil) { _ in print("phone disconnected") }
        let tick = DispatchSource.makeTimerSource(queue: .main)
        tick.schedule(deadline: .now() + 1, repeating: 1)
        var elapsed = 0.0
        tick.setEventHandler {
            elapsed += 1
            let s = tv.stats
            if s.received > 0 { print("t=\(Int(elapsed))s phones=\(s.phones) received=\(s.received) duplicates=\(s.duplicates) gaps=\(s.gaps) stale=\(s.stale)"); fflush(stdout) }
            guard elapsed >= seconds else { return }
            tick.cancel()
            print("TV summary: received=\(s.received) duplicates=\(s.duplicates) gaps=\(s.gaps) stale=\(s.stale) connects=\(connected)")
            report(arrivals)
            fflush(stdout)
            exit(0)
        }
        tick.resume()
        dispatchMain()
    }

    /// Lateness is arrival minus the phone's send time, above the fastest copy
    /// of the run (the two clocks differ by a fixed offset), so links compare
    /// on one baseline. "first" is the first copy of each seq, what the game gets.
    static func report(_ arrivals: [(link: PhonePad.Link, seq: UInt32, sent: UInt64, at: UInt64, dup: Bool)]) {
        guard let low = arrivals.map({ Int64(bitPattern: $0.at) &- Int64(bitPattern: $0.sent) }).min() else { print("nothing arrived"); return }
        func late(_ a: (link: PhonePad.Link, seq: UInt32, sent: UInt64, at: UInt64, dup: Bool)) -> Double {
            Double((Int64(bitPattern: a.at) &- Int64(bitPattern: a.sent)) - low) / 1e6
        }
        func line(_ label: String, _ set: [(link: PhonePad.Link, seq: UInt32, sent: UInt64, at: UInt64, dup: Bool)], extra: String) {
            let seqs = Set(set.map(\.seq))
            guard let lo = seqs.min(), let hi = seqs.max() else { return }
            let span = Int(hi - lo) + 1
            let lost = span - seqs.count
            var firstLate: [UInt32: Double] = [:]
            for a in set { let l = late(a); if firstLate[a.seq].map({ l < $0 }) ?? true { firstLate[a.seq] = l } }
            let l = firstLate.values.sorted()
            func q(_ p: Double) -> Double { l[min(l.count - 1, Int(Double(l.count) * p))] }
            let n = Double(l.count)
            print(String(format: "%@ seqs=%d lost=%d (%.2f%%) late median=%.1fms p95=%.1fms p99=%.1fms max=%.0fms over20=%.2f%% over50=%.2f%%%@",
                         label, l.count, lost, 100 * Double(lost) / Double(span), q(0.5), q(0.95), q(0.99), l.last!,
                         100 * Double(l.filter { $0 > 20 }.count) / n, 100 * Double(l.filter { $0 > 50 }.count) / n, extra))
        }
        for link in PhonePad.Link.allCases {
            let on = arrivals.filter { $0.link == link }
            guard !on.isEmpty else { continue }
            let firsts = on.filter { !$0.dup }.count
            line(String(format: "link %-9@", link.rawValue), on, extra: String(format: " first=%.1f%%", 100 * Double(firsts) / Double(on.count)))
        }
        line("first copy    ", arrivals, extra: "")
    }

    static func loopback(_ seconds: Double) {
        let tv = PhonePadReceiver()
        tv.title = "SLUS-00031"
        var last: PhonePadPacket?
        tv.onPacket = { p, _, dup in if !dup { last = p } }
        tv.onListening = { port in
            // Both Wi-Fi links to one address: two flows from one phone, as on a device with two links.
            PhonePadScript.run(seconds: seconds, endpoint: .hostPort(host: "127.0.0.1", port: port), links: [.wifi, .direct]) { json in
                print(json)
                let s = tv.stats
                print("TV: received=\(s.received) duplicates=\(s.duplicates) gaps=\(s.gaps) stale=\(s.stale) phones=\(s.phones)")
                if let pad = tv.controllers.first?.extendedGamepad, let last {
                    expect(abs(pad.leftThumbstick.xAxis.value - Float(last.axes[0]) / 32767) < 0.001, "TV pad matches the last packet")
                    expect(abs(pad.rightTrigger.value - Float(last.r2) / 255) < 0.01, "TV R2 matches the last pedal")
                }
                expect(s.phones == 1, "two links make one phone")
                expect(s.duplicates > s.received / 2, "second copies are dropped (\(s.duplicates) of \(s.received))")
                expect(s.received > 0 && json.contains("\"echoed\""), "echoes came back")
                expect(json.contains("\"direct\"") && json.contains("\"wifi\""), "round trips per link")
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    expect(tv.controllers.isEmpty, "phone removed after it stops")
                    exit(failed ? 1 : 0)
                }
            }
        }
        tv.start(name: "PhonePad loopback", port: .any, links: [.wifi])
        dispatchMain()
    }
}
