import AppKit
import ServiceManagement
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = Store()
    var panel: NSPanel!
    var server: Server?
    var phoneServer: Server?
    var phoneIP: String?
    var cert: (name: String, identity: sec_identity_t)?
    var certAt = Date.distantPast
    var statusItem: NSStatusItem!
    var enteredAt: Date?

    func applicationDidFinishLaunching(_ note: Notification) {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.ignoresMouseEvents = true  // clicks pass through unless the pointer is on the notch (see hover)
        panel.contentView = ClickThroughHost(rootView: NotchView(store: store))
        place()
        if !store.testing { panel.orderFrontRegardless() }  // a test copy on screen takes real clicks
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.place()
        }

        let port = UInt16(ProcessInfo.processInfo.environment["CLAWD_NOTCH_PORT"] ?? "") ?? 47474
        do { server = try Server(port: port) { [store] in store.handle($0, $1, $2, $3) } } catch { print("can't listen on \(port):", error) }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(size: NSSize(width: 16, height: 10), flipped: false) { rect in
            NSGraphicsContext.current?.imageInterpolation = .none
            images["icon"]![0].draw(in: rect)
            return true
        }
        let menu = NSMenu()
        let login = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin(_:)), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Clawd Notch", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu

        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in self?.hover() }
        store.scan()
        startPhone()
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.store.now = Date()
            self?.store.scan()
            self?.startPhone()
        }
    }

    /// The phone page listens on this Mac's Tailscale address only, and only the phone named in the config may connect.
    /// Waits for Tailscale to come up, and follows the address if it changes.
    func startPhone() {
        // https (which the phone needs for its own notifications) with Tailscale's certificate; checked daily, as Tailscale renews it
        if !store.testing, Date().timeIntervalSince(certAt) > 86400 {
            certAt = Date()
            DispatchQueue.global().async {
                let c = tailscaleCert()
                DispatchQueue.main.async {
                    guard let c else { self.certAt = Date().addingTimeInterval(60 - 86400); return }  // Tailscale not up yet: retry in a minute
                    self.cert = c
                    self.phoneIP = nil  // restart the page with it
                }
            }
        }
        let ip = store.testing ? "127.0.0.1" : tailscaleIP()
        guard ip != phoneIP else { return }
        phoneServer?.stop()
        phoneServer = nil
        store.phoneHost = nil
        phoneIP = ip
        guard let ip else { return }
        let port = UInt16(ProcessInfo.processInfo.environment["CLAWD_NOTCH_PHONE_PORT"] ?? "") ?? 47480
        let allow: ((String) -> Bool)? = store.testing ? nil : { [store] peer in peer == store.config["phone"] as? String }
        do {
            phoneServer = try Server(host: ip, port: port, tls: cert?.identity, allow: allow) { [store] in store.phone($0, $1, $2, $3) }
            store.phoneHost = cert.map { "https://\($0.name):\(port)" } ?? "http://\(ip):\(port)"
        } catch { print("phone page can't listen on \(ip):\(port):", error) }
    }

    /// Sit on the screen with the notch; on a Mac without one, under the middle of the menu bar.
    func place() {
        let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens[0]
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            store.notch = CGSize(width: right.minX - left.maxX, height: screen.safeAreaInsets.top)
        } else {
            store.notch = CGSize(width: 0, height: max(24, screen.frame.maxY - screen.visibleFrame.maxY))
        }
        let w: CGFloat = 640, h: CGFloat = 800  // room for 8 rows plus a question; the empty part takes no clicks
        panel.setFrame(NSRect(x: screen.frame.midX - w / 2, y: screen.frame.maxY - h, width: w, height: h), display: true)
    }

    /// Open after the pointer rests on the notch for a moment, so passing by on the way to the menu bar doesn't.
    func hover() {
        guard let screen = panel.screen else { return }
        let size = store.size
        let w = max(size.width, store.notch.width), h = max(size.height, store.notch.height)
        let zone = NSRect(x: screen.frame.midX - w / 2, y: screen.frame.maxY - h, width: w, height: h + 1)
        let inside = zone.contains(NSEvent.mouseLocation)
        if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }  // take clicks only on the notch itself
        if inside {
            if enteredAt == nil { enteredAt = Date() }
            if !store.hovering, Date().timeIntervalSince(enteredAt!) > 0.2 { store.hovering = true }
        } else {
            enteredAt = nil
            if store.hovering { store.hovering = false }
        }
    }

    @objc func toggleLogin(_ item: NSMenuItem) {
        let app = SMAppService.mainApp
        do { try app.status == .enabled ? app.unregister() : app.register() } catch { NSSound.beep() }
        item.state = app.status == .enabled ? .on : .off
    }
}

/// The panel never becomes the key window, so the first click has to count.
final class ClickThroughHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// This Mac's address on the tailnet (100.64.0.0/10), once Tailscale is connected.
func tailscaleIP() -> String? {
    var list: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&list) == 0, let first = list else { return nil }
    defer { freeifaddrs(list) }
    for p in sequence(first: first, next: { $0.pointee.ifa_next }) {
        guard let sa = p.pointee.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) else { continue }
        let a = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
        if a >> 24 == 100, a >> 16 & 0xC0 == 0x40 { return "\(a >> 24).\(a >> 16 & 0xFF).\(a >> 8 & 0xFF).\(a & 0xFF)" }
    }
    return nil
}

/// This Mac's Tailscale name and its Let's Encrypt certificate, straight from Tailscale (nothing written to disk), or nil.
func tailscaleCert() -> (name: String, identity: sec_identity_t)? {
    guard #available(macOS 15, *) else { return nil }  // in-memory PKCS#12 import
    let ts = "/Applications/Tailscale.app/Contents/MacOS/Tailscale"
    guard let status = run(ts, ["status", "--json"]),
          let me = ((try? JSONSerialization.jsonObject(with: status)) as? [String: Any])?["Self"] as? [String: Any],
          let name = (me["DNSName"] as? String)?.trimmingCharacters(in: CharacterSet(charactersIn: ".")), name.hasSuffix(".ts.net"),
          let pem = run(ts, ["cert", "--cert-file", "-", "--key-file", "-", name]).map({ String(decoding: $0, as: UTF8.self) }),
          let keyStart = pem.range(of: "-----BEGIN [A-Z ]*PRIVATE KEY-----", options: .regularExpression),
          let keyEnd = pem.range(of: "-----END [A-Z ]*PRIVATE KEY-----\n?", options: .regularExpression, range: keyStart.upperBound..<pem.endIndex)
    else { return nil }
    // openssl reads its input twice (key, then certificates), which a pipe can't give it: the public chain goes in a
    // temporary file and only the private key through the pipe, so the key never touches the disk.
    let chainFile = FileManager.default.temporaryDirectory.appendingPathComponent("clawd-notch-chain-\(UUID().uuidString).pem")
    defer { try? FileManager.default.removeItem(at: chainFile) }
    guard (try? pem.replacingCharacters(in: keyStart.lowerBound..<keyEnd.upperBound, with: "").write(to: chainFile, atomically: true, encoding: .utf8)) != nil,
          let p12 = run("/usr/bin/openssl", ["pkcs12", "-export", "-in", chainFile.path, "-inkey", "/dev/stdin", "-passout", "pass:clawd"],
                        input: Data(pem[keyStart.lowerBound..<keyEnd.upperBound].utf8)) else { return nil }
    var items: CFArray?
    let options = [kSecImportExportPassphrase: "clawd", kSecImportToMemoryOnly: true] as [CFString: Any]
    guard SecPKCS12Import(p12 as CFData, options as CFDictionary, &items) == errSecSuccess,
          let item = (items as? [[CFString: Any]])?.first, let identity = item[kSecImportItemIdentity],
          let chain = item[kSecImportItemCertChain] as? [SecCertificate],
          let tls = sec_identity_create_with_certificates(identity as! SecIdentity, chain as CFArray) else { return nil }
    return (name, tls)
}

/// Runs a tool and returns what it printed, or nil if it failed.
func run(_ path: String, _ args: [String], input: Data? = nil) -> Data? {
    let p = Process(), out = Pipe(), inPipe = Pipe()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    if input != nil { p.standardInput = inPipe }
    guard (try? p.run()) != nil else { return nil }
    if let input {
        inPipe.fileHandleForWriting.write(input)
        try? inPipe.fileHandleForWriting.close()
    }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return p.terminationStatus == 0 ? data : nil
}

let delegate = AppDelegate()
NSApplication.shared.delegate = delegate
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.run()
