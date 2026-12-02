import Foundation
import Network

/// Just enough HTTP for curl and one phone: one request per connection, answered (now or later) and closed.
final class Server {
    typealias Handler = (_ path: String, _ body: Data, _ headers: [String: String], _ reply: @escaping (Data) -> Void) -> Void
    let listener: NWListener

    /// `allow` sees each caller's IP; a caller it refuses is hung up on before a byte is read. With `tls`, it speaks https.
    init(host: String = "127.0.0.1", port: UInt16, tls: sec_identity_t? = nil, allow: ((String) -> Bool)? = nil,
         handle: @escaping Handler) throws {
        let params = tls.map { identity in
            let options = NWProtocolTLS.Options()
            sec_protocol_options_set_local_identity(options.securityProtocolOptions, identity)
            return NWParameters(tls: options)
        } ?? .tcp
        params.requiredLocalEndpoint = .hostPort(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port)!)  // only this address, never all of them
        params.allowLocalEndpointReuse = true
        listener = try NWListener(using: params)
        listener.newConnectionHandler = { conn in
            if let allow {
                guard case .hostPort(let peer, _) = conn.endpoint, allow("\(peer)".split(separator: "%").first.map(String.init) ?? "")
                else { return conn.cancel() }
            }
            conn.start(queue: .main)
            Server.read(conn, Data(), handle)
        }
        listener.stateUpdateHandler = { if case .failed(let e) = $0 { print("server failed:", e) } }
        listener.start(queue: .main)
    }

    func stop() { listener.cancel() }

    private static func read(_ conn: NWConnection, _ buffer: Data, _ handle: @escaping Handler) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { data, _, done, error in
            var buf = buffer
            if let data { buf.append(data) }
            if let end = buf.range(of: Data("\r\n\r\n".utf8)) {
                let lines = String(decoding: buf[..<end.lowerBound], as: UTF8.self).split(separator: "\r\n")
                var headers: [String: String] = [:]
                for line in lines.dropFirst() {
                    if let colon = line.firstIndex(of: ":") {
                        headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                    }
                }
                let length = Int(headers["content-length"] ?? "") ?? 0
                let body = buf[end.upperBound...]
                if body.count >= length {
                    let request = lines.first?.split(separator: " ") ?? []
                    let path = request.dropFirst().first.map(String.init) ?? "/"
                    headers[":method"] = request.first.map(String.init) ?? ""
                    handle(path, Data(body.prefix(length)), headers) { out in
                        let reply = "HTTP/1.1 200 OK\r\nContent-Type: \(type(of: path))\r\nContent-Length: \(out.count)\r\n"
                            + "Cache-Control: no-store\r\nConnection: close\r\n\r\n"
                        conn.send(content: Data(reply.utf8) + out, completion: .contentProcessed { _ in conn.cancel() })
                    }
                    return
                }
            }
            if done || error != nil || buf.count > 64 << 20 { conn.cancel(); return }  // 64 MB cap: a huge tool result is dropped, not buffered forever
            read(conn, buf, handle)
        }
    }

    private static func type(of path: String) -> String {
        let file = path.split(separator: "?").first.map(String.init) ?? path
        if file == "/" || file.hasSuffix(".html") { return "text/html; charset=utf-8" }
        switch (file as NSString).pathExtension {
        case "js": return "text/javascript"
        case "css": return "text/css"
        case "png": return "image/png"
        case "svg": return "image/svg+xml"
        case "ico": return "image/x-icon"
        case "woff2": return "font/woff2"
        case "webmanifest": return "application/manifest+json"
        default: return "application/json"  // the API and the hook endpoints
        }
    }
}
