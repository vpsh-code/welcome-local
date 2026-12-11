// Welcome Bluetooth helper for macOS.
// Same private socket interface as scripts/platform/bluetooth-helper.py (Linux):
//   {"op":"scan"}                      -> {"cameras":[{"address":"AA:BB:.."}]}
//   {"op":"wifi-scan"}                 -> {"networks":[{"ssid","signal","allowed"}]}   (the camera's own scan)
//   {"op":"join","address","ssid","password","disposable":true} -> {"joined":true}
// It speaks the camera's framed protocol over Bluetooth Classic RFCOMM (macOS IOBluetooth).
// Secrets (the Wi-Fi password) are never logged.
import Foundation
import IOBluetooth

// MARK: - Protocol framing (pure, covered by --selftest)

func encodeFrame(_ payload: [UInt8]) -> [UInt8] {
    precondition(payload.count >= 2 && payload.count <= 255)
    let body = [UInt8(payload.count)] + payload
    let sum = body.reduce(0) { ($0 &+ Int($1)) & 255 }
    return [0x55] + body + [UInt8((256 - sum) & 255)]
}

/// Pull one complete frame's payload out of the front of `buffer`; nil if more bytes are needed.
func takeFrame(_ buffer: inout [UInt8]) throws -> [UInt8]? {
    guard let first = buffer.first else { return nil }
    guard first == 0x55 else { throw HelperError("Unexpected frame marker") }
    guard buffer.count >= 2 else { return nil }
    var header = 2
    var size = Int(buffer[1])
    if buffer[1] == 0 {
        guard buffer.count >= 4 else { return nil }
        size = Int(buffer[2]) << 8 | Int(buffer[3])
        header = 4
    }
    guard size >= 2 && size <= 1024 else { throw HelperError("Unexpected frame size") }
    guard buffer.count >= header + size + 1 else { return nil }
    let lengthBytes = Array(buffer[1..<header])
    let payload = Array(buffer[header..<header + size])
    let checksum = buffer[header + size]
    let total = (lengthBytes + payload + [checksum]).reduce(0) { ($0 &+ Int($1)) & 255 }
    guard total == 0 else { throw HelperError("Invalid checksum") }
    buffer.removeFirst(header + size + 1)
    return payload
}

struct HelperError: Error, CustomStringConvertible {
    let description: String
    init(_ d: String) { description = d }
}

struct CameraNetwork { let ssid: String; let security: UInt8; let signal: Int }

/// One 44-byte scan record: [0] ssid length, [2] security, [4...] ssid.
func parseNetworkRecord(_ data: [UInt8]) -> CameraNetwork? {
    guard data.count == 44, Int(data[0]) <= 32 else { return nil }
    let len = Int(data[0])
    let ssid = String(decoding: data[4..<4 + len], as: UTF8.self)
    return ssid.isEmpty ? nil : CameraNetwork(ssid: ssid, security: data[2], signal: 0)
}

func le16(_ v: Int) -> [UInt8] { [UInt8(v & 255), UInt8((v >> 8) & 255)] }
func le32(_ v: UInt32) -> [UInt8] { (0..<4).map { UInt8((v >> (8 * UInt32($0))) & 255) } }

func joinRequest(ssid: [UInt8], password: [UInt8], security: UInt8) -> [UInt8] {
    var payload = le32(0) + le32(UInt32(security)) + le32(UInt32(password.count)) + le32(UInt32(ssid.count)) + le32(0) + le32(0)
    payload += ssid + password + [1]   // Wi-Fi power mode: default
    return le16(0x0033) + le16(payload.count) + payload
}

func selfTest() -> Int32 {
    var failures = 0
    func check(_ ok: Bool, _ what: String) { if !ok { failures += 1; print("FAIL: \(what)") } else { print("ok: \(what)") } }
    check(encodeFrame([0x00, 0x38, 0x00, 0x00]) == [0x55, 0x04, 0x00, 0x38, 0x00, 0x00, 0xc4], "frame vector matches the Linux implementation")
    var buf = encodeFrame([0x00, 0x42, 0x01, 0x02]) + [0x55]
    check((try? takeFrame(&buf)) ?? nil == [0x00, 0x42, 0x01, 0x02] && buf == [0x55], "frame round trip leaves the next frame")
    var bad = encodeFrame([0x00, 0x42, 0x01, 0x02]); bad[bad.count - 1] ^= 1
    check((try? takeFrame(&bad)) == nil, "bad checksum rejected")
    var rec = [UInt8](repeating: 0, count: 44); rec[0] = 3; rec[2] = 0x84; rec[4] = 0x61; rec[5] = 0x62; rec[6] = 0x63
    check(parseNetworkRecord(rec)?.ssid == "abc" && parseNetworkRecord(rec)?.security == 0x84, "network record parsed")
    let jr = joinRequest(ssid: [0x61], password: Array("12345678".utf8), security: 0x84)
    check(jr.prefix(4) == [0x33, 0x00, UInt8(jr.count - 4), 0x00], "join request header")
    print(failures == 0 ? "SELFTEST PASS" : "SELFTEST FAIL")
    return failures == 0 ? 0 : 1
}

// MARK: - Logging (no secrets)

let logFile: FileHandle? = {
    let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs")
    let url = dir.appendingPathComponent("welcome-bluetooth.log")
    if !FileManager.default.fileExists(atPath: url.path) { FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600]) }
    return try? FileHandle(forWritingTo: url)
}()
func log(_ message: String) {
    let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
    FileHandle.standardError.write(Data(line.utf8))
    _ = try? logFile?.seekToEnd()
    try? logFile?.write(contentsOf: Data(line.utf8))
}

// MARK: - Bluetooth session (all calls happen on the main thread; waits pump the run loop)

let netatmoUUID: [UInt8] = [0x00, 0x00, 0xca, 0xfe, 0xc7, 0x7f, 0x11, 0xe2, 0x8b, 0x8b, 0x08, 0x00, 0x20, 0x0c, 0x9a, 0x66]

func pump(until done: () -> Bool, timeout: TimeInterval) -> Bool {
    // `done` may consume what it finds (it reads a frame), so it must be called exactly once per check
    // and never again after it has said yes.
    let deadline = ProcessInfo.processInfo.systemUptime + timeout   // steady clock
    while true {
        if done() { return true }
        if ProcessInfo.processInfo.systemUptime >= deadline { return false }
        _ = CFRunLoopRunInMode(CFRunLoopMode.defaultMode, 0.05, false)
    }
}

// The Mac keeps only a weak reference to a search's listener, so it must outlive the search.
var activeInquirer: Inquirer?
var activeInquiry: IOBluetoothDeviceInquiry?

final class Inquirer: NSObject, IOBluetoothDeviceInquiryDelegate {
    var finished = false
    func deviceInquiryComplete(_ sender: IOBluetoothDeviceInquiry!, error: IOReturn, aborted: Bool) { finished = true }
}

func formatAddress(_ raw: String) -> String { raw.replacingOccurrences(of: "-", with: ":").uppercased() }

func findCameras() -> [String] {
    var found = Set<String>()
    func isCamera(_ name: String?) -> Bool {
        let n = (name ?? "").lowercased()
        return n.contains("netatmo") || n.contains("welcome")
    }
    // 1. Devices the Mac already knows (what System Settings lists).
    var seen = [IOBluetoothDevice]()
    for case let d as IOBluetoothDevice in (IOBluetoothDevice.recentDevices(40) ?? []) { seen.append(d) }
    for case let d as IOBluetoothDevice in (IOBluetoothDevice.pairedDevices() ?? []) where !seen.contains(where: { $0.addressString == d.addressString }) { seen.append(d) }
    for d in seen {
        let address = d.addressString.map(formatAddress) ?? "?"
        log("scan: known \(d.name ?? "(no name)") \(address)")
        if isCamera(d.name) { found.insert(address) }
    }
    // 2. A nearby search.
    if found.isEmpty {
        let inquirer = Inquirer()
        activeInquirer = inquirer
        if let inquiry = IOBluetoothDeviceInquiry(delegate: inquirer) {
            activeInquiry = inquiry
            inquiry.inquiryLength = 10
            inquiry.updateNewDeviceNames = true
            let started = inquiry.start()
            log("scan: nearby search started (status \(started))")
            if started == kIOReturnSuccess { _ = pump(until: { inquirer.finished }, timeout: 15) }
            inquiry.stop()
            _ = pump(until: { false }, timeout: 0.5)   // let the Mac finish its callbacks before the listener is dropped
            let heardNearby = (inquiry.foundDevices() ?? []).compactMap { $0 as? IOBluetoothDevice }
            for d in heardNearby {
                if (d.name ?? "").isEmpty { _ = d.remoteNameRequest(nil) }
                log("scan: nearby \(d.name ?? "(no name)")")
                if isCamera(d.name), let a = d.addressString { found.insert(formatAddress(a)) }
            }
            inquiry.delegate = nil
        }
        activeInquiry = nil
        activeInquirer = nil
    }
    log("scan: \(found.count) camera(s) found")
    return found.sorted()
}

final class Session: NSObject, IOBluetoothRFCOMMChannelDelegate, IOBluetoothDevicePairDelegate {
    var channel: IOBluetoothRFCOMMChannel?
    var device: IOBluetoothDevice?
    let started = Date()
    func note(_ m: String) { log("  [\(String(format: "%.1f", Date().timeIntervalSince(started)))s] \(m)") }
    var buffer = [UInt8]()
    var opened = false, openStatus: IOReturn = 0, closed = false
    var sdpDone = false, sdpStatus: IOReturn = 0
    var pairDone = false, pairError: IOReturn = 0

    func rfcommChannelOpenComplete(_ rfcommChannel: IOBluetoothRFCOMMChannel!, status error: IOReturn) { opened = true; openStatus = error }
    func rfcommChannelData(_ rfcommChannel: IOBluetoothRFCOMMChannel!, data dataPointer: UnsafeMutableRawPointer!, length dataLength: Int) {
        buffer.append(contentsOf: UnsafeBufferPointer(start: dataPointer.assumingMemoryBound(to: UInt8.self), count: dataLength))
    }
    func rfcommChannelClosed(_ rfcommChannel: IOBluetoothRFCOMMChannel!) { closed = true }
    @objc func sdpQueryComplete(_ device: IOBluetoothDevice!, status: IOReturn) { sdpDone = true; sdpStatus = status }
    func devicePairingFinished(_ sender: Any!, error: IOReturn) { pairDone = true; pairError = error }
    func devicePairingUserConfirmationRequest(_ sender: Any!, numericValue: BluetoothNumericValue) {
        // The camera has no display: this is a "just works" pairing.
        (sender as? IOBluetoothDevicePair)?.replyUserConfirmation(true)
    }

    func connect(address: String) throws {
        guard let device = IOBluetoothDevice(addressString: address) else { throw HelperError("Invalid camera address") }
        self.device = device
        if !device.isPaired() {
            log("connect: pairing with the camera")
            guard let pair = IOBluetoothDevicePair(device: device) else { throw HelperError("Cannot start Bluetooth pairing") }
            pair.delegate = self
            guard pair.start() == kIOReturnSuccess else { throw HelperError("Bluetooth pairing could not start") }
            guard pump(until: { pairDone }, timeout: 30), pairError == kIOReturnSuccess else { throw HelperError("Bluetooth pairing did not complete. Turn the camera upside down and retry.") }
        }
        guard device.openConnection() == kIOReturnSuccess else { throw HelperError("Bluetooth connection failed") }
        guard device.requestAuthentication() == kIOReturnSuccess else { throw HelperError("The Bluetooth link could not be authenticated") }
        log("connect: link authenticated; looking up the camera service")
        guard device.performSDPQuery(self) == kIOReturnSuccess, pump(until: { sdpDone }, timeout: 15), sdpStatus == kIOReturnSuccess else { throw HelperError("Camera service lookup failed") }
        var uuidBytes = netatmoUUID
        let uuid = IOBluetoothSDPUUID(bytes: &uuidBytes, length: 16)
        guard let record = device.getServiceRecord(for: uuid) else { throw HelperError("Netatmo setup service missing") }
        var channelID: BluetoothRFCOMMChannelID = 0
        guard record.getRFCOMMChannelID(&channelID) == kIOReturnSuccess else { throw HelperError("Camera setup channel missing") }
        var ch: IOBluetoothRFCOMMChannel?
        guard device.openRFCOMMChannelAsync(&ch, withChannelID: channelID, delegate: self) == kIOReturnSuccess else { throw HelperError("Cannot open the camera channel") }
        channel = ch
        guard pump(until: { opened }, timeout: 20), openStatus == kIOReturnSuccess else { throw HelperError("The camera channel did not open") }
        log("connect: camera channel open")
        note("channel open")
    }

    func send(_ payload: [UInt8]) throws {
        var bytes = encodeFrame(payload)
        let status = bytes.withUnsafeMutableBytes { channel?.writeSync($0.baseAddress, length: UInt16($0.count)) ?? kIOReturnNotOpen }
        guard status == kIOReturnSuccess else { throw HelperError("Writing to the camera failed") }
    }
    func receive(timeout: TimeInterval) throws -> [UInt8] {
        var result: [UInt8]?
        var failure: Error?
        let began = ProcessInfo.processInfo.systemUptime
        defer { note("waited \(String(format: "%.1f", ProcessInfo.processInfo.systemUptime - began))s of up to \(Int(timeout))s") }
        _ = pump(until: {
            do { result = try takeFrame(&buffer) } catch { failure = error; return true }
            return result != nil || closed
        }, timeout: timeout)
        if let failure { throw failure }
        guard let result else {
            note("no frame; \(buffer.count) byte(s) waiting, closed=\(closed)")
            throw HelperError(closed ? "The camera closed the connection" : "The camera did not answer in time")
        }
        note("rx \(result.prefix(24).map { String(format: "%02x", $0) }.joined(separator: " "))\(result.count > 24 ? " …" : "") (\(result.count) bytes)")
        return result
    }
    func close() { _ = channel?.close(); channel = nil; _ = device?.closeConnection(); device = nil }

    // Application-level exchange (see research/bluetooth/wifi-provision.py).
    func openSessionAndScan() throws -> [CameraNetwork] {
        let greeting = try receive(timeout: 15)
        guard greeting.count == 4, greeting[0] == 0x00, greeting[1] == 0x38 else { throw HelperError("Unexpected camera greeting") }
        try send([0x00, 0x02, greeting[2], greeting[3], 0xff, 0x38])
        Thread.sleep(forTimeInterval: 0.1)
        try send([0x00, 0x3f, 0x00, 0x00, 0x00, 0x01, 0x01])
        var sessionOpen = false
        for _ in 0..<4 {
            let r = try receive(timeout: 5)
            if r.count == 6, r[0] == 0x00, r[1] == 0x41, r[2] == 0, r[3] == 0, r[5] == 0x3f {
                guard r[4] == 0 else { throw HelperError("The camera rejected the setup session") }
                sessionOpen = true; break
            }
        }
        guard sessionOpen else { throw HelperError("The camera did not open a setup session") }
        log("session: open")
        try send([0x00, 0x43, 0x00, 0x01, 0x00, 0x01, 0x30, 0x00, 0x00, 0x00])
        var initialised = false
        for _ in 0..<4 {
            let r = try receive(timeout: 10)
            if r[0] == 0x00, r[1] == 0x41 { continue }
            if r[0] == 0x00, r[1] == 0x42 || r[1] == 0x43, r.count >= 6 {
                try send([0x00, 0x02, r[2], r[3], 0x00, r[1]])
                guard Array(r[6...]) == [0x3f, 0x00, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00] else { throw HelperError("The camera Wi-Fi did not start") }
                initialised = true; break
            }
        }
        guard initialised else { throw HelperError("The camera Wi-Fi did not start") }
        log("session: camera Wi-Fi ready; scanning")
        try send([0x00, 0x43, 0x00, 0x02, 0x00, 0x01, 0x31, 0x00, 0x00, 0x00])
        var networks = [String: CameraNetwork]()
        for _ in 0..<256 {
            let m = try receive(timeout: 30)
            if m[0] == 0x00, m[1] == 0x41 { guard m.count == 6, m[4] == 0 else { throw HelperError("Camera rejected the scan") }; continue }
            guard m[0] == 0x00, m[1] == 0x42, m.count >= 10 else { throw HelperError("Unexpected scan response") }
            try send([0x00, 0x02, m[2], m[3], 0x00, 0x42])
            let command = Int(m[6]) | Int(m[7]) << 8, length = Int(m[8]) | Int(m[9]) << 8
            let data = Array(m[10...])
            guard data.count == length else { throw HelperError("Scan payload length mismatch") }
            if command == 0x003e {
                if let n = parseNetworkRecord(data) { networks[n.ssid] = n }
            } else if command == 0x003f {
                guard data.count == 4, data == [0, 0, 0, 0] else { throw HelperError("The camera scan failed") }
                log("session: scan complete, \(networks.count) network(s)")
                return Array(networks.values)
            } else { throw HelperError("Unexpected scan command") }
        }
        throw HelperError("Scan did not finish")
    }

    func transaction(_ id: Int, _ request: [UInt8]) throws {
        let tid = [UInt8(id >> 8), UInt8(id & 255)]
        try send([0x00, 0x43] + tid + [0x00, 0x01] + request)
        let deadline = Date().addingTimeInterval(40)
        for _ in 0..<32 {
            let remaining = deadline.timeIntervalSinceNow
            guard remaining > 0 else { throw HelperError("The camera did not finish in time") }
            let a = try receive(timeout: remaining)
            if a[0] == 0x00, a[1] == 0x41 { guard a.count == 6, Array(a[2..<4]) == tid, a[4] == 0, a[5] == 0x43 else { throw HelperError("Camera rejected the step") }; continue }
            guard a.count >= 10, a[0] == 0x00, a[1] == 0x42, a[4] == 0, a[5] == 1 else { throw HelperError("Unexpected camera response") }
            try send([0x00, 0x02, a[2], a[3], 0x00, 0x42])
            let command = Int(a[6]) | Int(a[7]) << 8, length = Int(a[8]) | Int(a[9]) << 8
            guard command == 0x003f, length == 4, a.count == 14 else { throw HelperError("Invalid camera acknowledgement") }
            let status = Int32(bitPattern: UInt32(a[10]) | UInt32(a[11]) << 8 | UInt32(a[12]) << 16 | UInt32(a[13]) << 24)
            guard status == 0 else { throw HelperError("The camera refused (code \(status))") }
            return
        }
        throw HelperError("Too many camera responses")
    }

    func join(ssid: String, password: String, networks: [CameraNetwork]) throws {
        let seen = networks.first(where: { $0.ssid == ssid })
        note("camera sees \(networks.count) network(s); chosen network \(seen == nil ? "NOT seen" : "seen, security 0x" + String(seen!.security, radix: 16))")
        guard let seen else { throw HelperError("The camera cannot see that network. It needs 2.4 GHz and to be near the router.") }
        let security = seen.security
        guard security == 0x84 else { throw HelperError("Choose a 2.4 GHz WPA2-Personal (AES) network (the camera reports security 0x\(String(security, radix: 16)))") }
        let request = joinRequest(ssid: Array(ssid.utf8), password: Array(password.utf8), security: security)
        try send([0x00, 0x43, 0x00, 0x03, 0x00, 0x01] + request)
        log("join: request sent")
        let deadline = Date().addingTimeInterval(45)
        for _ in 0..<32 {
            let remaining = deadline.timeIntervalSinceNow
            guard remaining > 0 else { throw HelperError("The camera did not join in time") }
            let a = try receive(timeout: remaining)
            if a[0] == 0x00, a[1] == 0x41 { guard a.count == 6, a[4] == 0 else { throw HelperError("Camera rejected the join") }; continue }
            guard a.count >= 10, a[0] == 0x00, a[1] == 0x42 else { throw HelperError("Unexpected join response") }
            try send([0x00, 0x02, a[2], a[3], 0x00, 0x42])
            let command = Int(a[6]) | Int(a[7]) << 8, length = Int(a[8]) | Int(a[9]) << 8
            guard command == 0x003f, length == 4, a.count == 14 else { throw HelperError("Unexpected join result") }
            let status = Int32(bitPattern: UInt32(a[10]) | UInt32(a[11]) << 8 | UInt32(a[12]) << 16 | UInt32(a[13]) << 24)
            note("join answer code \(status)")
            guard status == 0 else { throw HelperError("The camera refused that network (code \(status))") }
            log("join: associated; requesting an address")
            try transaction(4, le16(0x0034) + le16(4) + le32(30000))
            log("join: address assigned; checking the network")
            try transaction(5, le16(0x003a) + le16(4) + le32(0))
            log("join: complete")
            return
        }
        throw HelperError("No join result")
    }
}

func runTool(_ path: String, _ args: [String]) -> String {
    let p = Process(); p.executableURL = URL(fileURLWithPath: path); p.arguments = args
    let out = Pipe(); p.standardOutput = out; p.standardError = Pipe()
    do { try p.run() } catch { return "" }
    let data = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
    return String(decoding: data, as: UTF8.self)
}

/// Wi-Fi networks this Mac has joined before (no location permission needed), current network first.
func macWifiNetworks() -> [String] {
    let ports = runTool("/usr/sbin/networksetup", ["-listallhardwareports"])
    var device = "en0"
    var lines = ports.split(separator: "\n").map(String.init)
    for (i, l) in lines.enumerated() where l.contains("Hardware Port: Wi-Fi") || l.contains("Hardware Port: AirPort") {
        if i + 1 < lines.count, let d = lines[i + 1].split(separator: ":").last { device = d.trimmingCharacters(in: .whitespaces) }
        break
    }
    lines = runTool("/usr/sbin/networksetup", ["-listpreferredwirelessnetworks", device]).split(separator: "\n").map(String.init)
    let names = lines.dropFirst().map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && (1...32).contains($0.utf8.count) }
    var seenNames = Set<String>()
    let unique = names.filter { seenNames.insert($0).inserted }
    log("wifi-scan: \(unique.count) network(s) known to this Mac")
    return unique
}

var lastCamera: String?
var held: (session: Session, address: String, networks: [CameraNetwork], at: Date)?
func dropHeld() { held?.session.close(); held = nil }

func handle(_ request: [String: Any]) -> [String: Any] {
    guard let op = request["op"] as? String else { return ["error": "Unsupported request"] }
    do {
        switch op {
        case "scan":
            dropHeld()
            let cameras = findCameras()
            lastCamera = cameras.first
            return ["cameras": cameras.map { ["address": $0] }]
        case "wifi-scan":
            // List what the CAMERA can see and join (2.4 GHz, WPA2), networks this Mac knows first.
            dropHeld()
            let known = macWifiNetworks()
            func rows(_ names: [String]) -> [[String: Any]] { names.map { ["ssid": $0, "signal": 60, "allowed": true] as [String: Any] } }
            guard let address = lastCamera else { return ["networks": rows(known)] }
            let s = Session()
            do {
                try s.connect(address: address)
                let list = try s.openSessionAndScan()
                held = (s, address, list, Date())   // keep the link open for the join that follows
                let visible = list.filter { $0.security == 0x84 }.map { $0.ssid }
                let ordered = visible.filter { known.contains($0) }.sorted { $0.lowercased() < $1.lowercased() }
                    + visible.filter { !known.contains($0) }.sorted { $0.lowercased() < $1.lowercased() }
                log("wifi-scan: camera sees \(list.count) network(s), \(visible.count) usable")
                return ["networks": rows(ordered)]
            } catch {
                s.close()
                log("wifi-scan: the camera could not list networks (\(error)); showing this Mac's networks")
                return ["networks": rows(known)]
            }
        case "join":
            guard request["disposable"] as? Bool == true,
                  let address = request["address"] as? String, let ssid = request["ssid"] as? String,
                  let password = request["password"] as? String,
                  (1...32).contains(ssid.utf8.count), (8...63).contains(password.utf8.count),
                  !password.contains("\n"), !password.contains("\r") else { return ["error": "Invalid input"] }
            let wanted = address.uppercased()
            let s: Session
            let list: [CameraNetwork]
            if let h = held, h.address.uppercased() == wanted, !h.session.closed, Date().timeIntervalSince(h.at) < 150 {
                s = h.session; list = h.networks; held = nil
                log("join: reusing the open camera link")
            } else {
                dropHeld()
                s = Session()
                do { try s.connect(address: wanted); list = try s.openSessionAndScan() } catch { s.close(); throw error }
            }
            defer { s.close() }
            try s.join(ssid: ssid, password: password, networks: list)
            return ["joined": true]
        default:
            return ["error": "Unsupported request"]
        }
    } catch {
        log("\(op): failed: \(error)")
        return ["error": "\(error)"]
    }
}

// MARK: - Private socket server

func serve(path: String) {
    let dir = (path as NSString).deletingLastPathComponent
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    unlink(path)
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    _ = withUnsafeMutableBytes(of: &addr.sun_path) { p in path.withCString { strncpy(p.baseAddress!.assumingMemoryBound(to: CChar.self), $0, p.count - 1) } }
    let bound = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
    guard bound == 0, listen(fd, 1) == 0 else { log("cannot open \(path)"); exit(1) }
    chmod(path, 0o600)
    log("ready; waiting for app requests (\(path))")
    Thread.detachNewThread {
        while true {
            let client = accept(fd, nil, nil)
            if client < 0 { continue }
            var data = Data(); var byte: UInt8 = 0
            while data.count < 4096, read(client, &byte, 1) == 1, byte != 10 { data.append(byte) }
            var response: [String: Any] = ["error": "Unsupported request"]
            if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                log("request: \(object["op"] as? String ?? "unknown")")
                response = handle(object)
            }
            if var out = try? JSONSerialization.data(withJSONObject: response) { out.append(10); _ = out.withUnsafeBytes { write(client, $0.baseAddress, out.count) } }
            close(client)
        }
    }
}

if CommandLine.arguments.contains("--selftest") { exit(selfTest()) }
let socketPath = CommandLine.arguments.count > 1 && !CommandLine.arguments[1].hasPrefix("--")
    ? CommandLine.arguments[1]
    : FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".welcome-local/run/bluetooth.sock").path
serve(path: socketPath)
RunLoop.main.run()
