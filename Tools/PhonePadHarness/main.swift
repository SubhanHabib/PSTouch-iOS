// Checks and measures the phone controller link without a game.
//
//   swiftc -O -parse-as-library Tools/PhonePadHarness/main.swift Sources/RecompGamepadUI/PhonePadLink.swift -o phonepad
//   ./phonepad check                 packet and gamepad mapping
//   ./phonepad loopback 10           phone and TV in one process over 127.0.0.1
//   ./phonepad receive 60 [name]     a TV: advertise over Bonjour, print what arrives
//   ./phonepad send 30 [host port]   a phone: the timed test against a TV
//
// Build it for the tvOS Simulator (-target arm64-apple-tvos17.0-simulator
// -sdk $(xcrun --sdk appletvsimulator --show-sdk-path)) and run it with
// `xcrun simctl spawn <tv> ./phonepad receive 60`.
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
        p.seq = 0xFFFF_FFF0; p.sent = 123_456_789_012; p.buttons = 0b1010_0000_1000_0001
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
        let tv = PhonePadReceiver()
        tv.title = "SLUS-00031"
        var arrivals: [UInt64] = []
        var oneWay: [Double] = []   // same clock only when both ends run on one Mac
        var skew: [Int64] = []      // arrival minus send time, any two clocks: its spread is the uplink jitter
        var held = PhonePadPacket()
        let dump = ProcessInfo.processInfo.environment["PHONEPAD_DUMP"] != nil   // one line per packet: pkt,seq,sent,arrived
        tv.onPhone = { print("phone at \($0)"); fflush(stdout) }
        tv.onPacket = { p in
            let now = DispatchTime.now().uptimeNanoseconds
            if (p.buttons, p.l2, p.r2, p.axes) != (held.buttons, held.l2, held.r2, held.axes) {
                held = p
                print(String(format: "input buttons=0x%04x l2=%d r2=%d sticks=%@", p.buttons, p.l2, p.r2, p.axes.map(String.init).joined(separator: ",")))
                fflush(stdout)
            }
            arrivals.append(now)
            if dump { print("pkt,\(p.seq),\(p.sent),\(now)") }
            skew.append(Int64(bitPattern: now) &- Int64(bitPattern: p.sent))
            if now > p.sent { oneWay.append(Double(now - p.sent) / 1e6) }
        }
        tv.onListening = { print("listening on port \($0) as \(name ?? "this device")"); fflush(stdout) }
        tv.start(name: name)
        var connected = 0
        NotificationCenter.default.addObserver(forName: .GCControllerDidConnect, object: nil, queue: nil) { _ in connected += 1; print("phone connected") }
        NotificationCenter.default.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: nil) { _ in print("phone disconnected") }
        let tick = DispatchSource.makeTimerSource(queue: .main)
        tick.schedule(deadline: .now() + 1, repeating: 1)
        var elapsed = 0.0
        tick.setEventHandler {
            elapsed += 1
            let s = tv.stats
            if s.received > 0 { print("t=\(Int(elapsed))s phones=\(s.phones) received=\(s.received) gaps=\(s.gaps) stale=\(s.stale)"); fflush(stdout) }
            guard elapsed >= seconds else { return }
            tick.cancel()
            let gapsMs = zip(arrivals.dropFirst(), arrivals).map { Double($0 - $1) / 1e6 }.sorted()
            func q(_ p: Double) -> Double { gapsMs.isEmpty ? 0 : gapsMs[min(gapsMs.count - 1, Int(Double(gapsMs.count) * p))] }
            print(String(format: "TV summary: received=%d gaps=%d stale=%d connects=%d arrival gap median=%.1fms p99=%.1fms max=%.1fms",
                         s.received, s.gaps, s.stale, connected, q(0.5), q(0.99), gapsMs.last ?? 0))
            let w = oneWay.sorted()
            if !w.isEmpty, w[w.count / 2] < 1000 {
                print(String(format: "one way (same Mac clock): median=%.2fms p99=%.2fms max=%.1fms over50=%d first10=%@",
                             w[w.count / 2], w[min(w.count - 1, Int(Double(w.count) * 0.99))], w.last!, w.filter { $0 > 50 }.count,
                             oneWay.prefix(10).map { String(format: "%.0f", $0) }.joined(separator: ",")))
            }
            if let low = skew.min() {
                let late = skew.map { Double($0 - low) / 1e6 }.sorted()
                func at(_ p: Double) -> Double { late[min(late.count - 1, Int(Double(late.count) * p))] }
                print(String(format: "one way above the fastest packet (phone to TV, any clocks): median=%.1fms p95=%.1fms p99=%.1fms max=%.1fms over20=%d over50=%d of %d",
                             at(0.5), at(0.95), at(0.99), late.last!, late.filter { $0 > 20 }.count, late.filter { $0 > 50 }.count, late.count))
            }
            fflush(stdout)
            exit(0)
        }
        tick.resume()
        dispatchMain()
    }

    static func loopback(_ seconds: Double) {
        let tv = PhonePadReceiver()
        tv.title = "SLUS-00031"
        var last: PhonePadPacket?
        tv.onPacket = { last = $0 }
        tv.onListening = { port in
            PhonePadScript.run(seconds: seconds, endpoint: .hostPort(host: "127.0.0.1", port: port)) { json in
                print(json)
                let s = tv.stats
                print("TV: received=\(s.received) gaps=\(s.gaps) stale=\(s.stale) phones=\(s.phones)")
                if let pad = tv.controllers.first?.extendedGamepad, let last {
                    expect(abs(pad.leftThumbstick.xAxis.value - Float(last.axes[0]) / 32767) < 0.001, "TV pad matches the last packet")
                    expect(abs(pad.rightTrigger.value - Float(last.r2) / 255) < 0.01, "TV R2 matches the last pedal")
                }
                expect(s.received > 0 && json.contains("\"echoed\""), "echoes came back")
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    expect(tv.controllers.isEmpty, "phone removed after it stops")
                    exit(failed ? 1 : 0)
                }
            }
        }
        tv.start(name: "PhonePad loopback", port: .any)
        dispatchMain()
    }
}
