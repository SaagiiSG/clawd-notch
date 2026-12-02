import CryptoKit
import Foundation

/// Web Push to the phone's Home Screen app, so a tap on the ping opens the app itself (RFC 8291 + VAPID, no library).
/// The text is encrypted for the phone, so Apple's push service carries it without reading it.
final class Push {
    private let file = URL(fileURLWithPath: NSHomeDirectory() + "/.config/clawd-notch-push.json")
    private var saved: [String: Any]
    private let key: P256.Signing.PrivateKey  // this Mac's VAPID key: the phone only accepts pushes signed with it

    init() {
        saved = (try? JSONSerialization.jsonObject(with: Data(contentsOf: file))) as? [String: Any] ?? [:]
        if let raw = (saved["vapid"] as? String).flatMap({ Data(base64Encoded: $0) }),
           let k = try? P256.Signing.PrivateKey(rawRepresentation: raw) {
            key = k
        } else {
            key = P256.Signing.PrivateKey()
            saved["vapid"] = key.rawRepresentation.base64EncodedString()
            save()
        }
    }

    var publicKey: String { b64url(key.publicKey.x963Representation) }
    var subscribed: Bool { saved["sub"] != nil }

    /// The phone's subscription, as PushSubscription.toJSON() gives it. One phone, so a new one replaces the old.
    func subscribe(_ sub: [String: Any]) -> Bool {
        guard let endpoint = (sub["endpoint"] as? String).flatMap(URL.init), endpoint.scheme == "https",
              let keys = sub["keys"] as? [String: Any], (keys["p256dh"] as? String).flatMap(unb64url)?.count == 65,
              (keys["auth"] as? String).flatMap(unb64url)?.count == 16 else { return false }
        saved["sub"] = ["endpoint": endpoint.absoluteString, "keys": keys]
        save()
        return true
    }

    func send(_ payload: [String: Any]) {
        guard let sub = saved["sub"] as? [String: Any], let endpoint = (sub["endpoint"] as? String).flatMap(URL.init),
              let keys = sub["keys"] as? [String: Any], let ua = (keys["p256dh"] as? String).flatMap(unb64url),
              let auth = (keys["auth"] as? String).flatMap(unb64url), let plain = try? JSONSerialization.data(withJSONObject: payload),
              let body = try? encrypt(plain, ua: ua, auth: auth) else { return }
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.httpBody = body
        req.setValue("aes128gcm", forHTTPHeaderField: "Content-Encoding")
        req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        req.setValue("3600", forHTTPHeaderField: "TTL")  // phone off for over an hour: the ping is stale anyway
        req.setValue("high", forHTTPHeaderField: "Urgency")
        req.setValue("vapid t=\(jwt(for: endpoint)), k=\(publicKey)", forHTTPHeaderField: "Authorization")
        URLSession.shared.dataTask(with: req) { data, res, error in
            let code = (res as? HTTPURLResponse)?.statusCode ?? 0  // 201 = Apple took it
            NSLog("Clawd push: %d %@ %@", code, String(decoding: data ?? Data(), as: UTF8.self), error?.localizedDescription ?? "")
            guard code == 404 || code == 410 else { return }
            DispatchQueue.main.async {  // the phone dropped it (app removed): ntfy takes over until the app subscribes again
                if (self.saved["sub"] as? [String: Any])?["endpoint"] as? String == endpoint.absoluteString {
                    self.saved["sub"] = nil
                    self.save()
                }
            }
        }.resume()
    }

    private func jwt(for endpoint: URL) -> String {
        let claims: [String: Any] = ["aud": "https://" + (endpoint.host ?? ""), "exp": Int(Date().timeIntervalSince1970) + 12 * 3600,
                                     "sub": "mailto:clawd-notch@example.com"]
        let input = b64url(Data(#"{"typ":"JWT","alg":"ES256"}"#.utf8)) + "."
            + b64url((try? JSONSerialization.data(withJSONObject: claims, options: .withoutEscapingSlashes)) ?? Data())
        return input + "." + b64url((try? key.signature(for: Data(input.utf8)).rawRepresentation) ?? Data())
    }

    private func save() {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONSerialization.data(withJSONObject: saved).write(to: file, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)  // holds the VAPID private key
    }
}

/// RFC 8291 message encryption, aes128gcm with one record. `local` and `salt` are parameters only for the RFC's test vector.
func encrypt(_ plain: Data, ua: Data, auth: Data, local: P256.KeyAgreement.PrivateKey = .init(),
             salt: Data = Data((0..<16).map { _ in UInt8.random(in: 0...255) })) throws -> Data {
    let asPublic = local.publicKey.x963Representation
    let ikm = try local.sharedSecretFromKeyAgreement(with: P256.KeyAgreement.PublicKey(x963Representation: ua))
        .hkdfDerivedSymmetricKey(using: SHA256.self, salt: auth, sharedInfo: Data("WebPush: info\0".utf8) + ua + asPublic, outputByteCount: 32)
    func derive(_ info: String, _ count: Int) -> Data {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: ikm, salt: salt, info: Data(info.utf8), outputByteCount: count).withUnsafeBytes { Data($0) }
    }
    let box = try AES.GCM.seal(plain + [2], using: SymmetricKey(data: derive("Content-Encoding: aes128gcm\0", 16)),
                               nonce: AES.GCM.Nonce(data: derive("Content-Encoding: nonce\0", 12)))
    return salt + Data([0, 0, 0x10, 0, 65]) + asPublic + box.ciphertext + box.tag  // record size 4096, then the key id
}

func b64url(_ d: Data) -> String {
    d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

func unb64url(_ s: String) -> Data? {
    let b = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
    return Data(base64Encoded: b + String(repeating: "=", count: (4 - b.count % 4) % 4))
}
