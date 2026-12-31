import CryptoKit
import Foundation

// Verify the CI key without printing its private material or bearer token.
// Apple's App Store Connect API uses ES256 JWTs with kid/iss/iat/exp/aud.
func base64URL(_ data: Data) -> String {
    data.base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

func token(privateKey: P256.Signing.PrivateKey, keyID: String, issuerID: String) throws -> String {
    let now = Int(Date().timeIntervalSince1970)
    let header: [String: Any] = ["alg": "ES256", "kid": keyID, "typ": "JWT"]
    let payload: [String: Any] = [
        "iss": issuerID, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1",
    ]
    let message = base64URL(try JSONSerialization.data(withJSONObject: header)) + "."
        + base64URL(try JSONSerialization.data(withJSONObject: payload))
    let signature = try privateKey.signature(for: Data(message.utf8))
    return message + "." + base64URL(signature.rawRepresentation)
}

if CommandLine.arguments.contains("--self-test") {
    let key = P256.Signing.PrivateKey()
    let restoredKey = try P256.Signing.PrivateKey(pemRepresentation: key.pemRepresentation)
    let jwt = try token(privateKey: restoredKey, keyID: "TESTKEY123", issuerID: "test-issuer")
    let parts = jwt.split(separator: ".")
    let encodedSignature = String(parts.last ?? "")
        .replacingOccurrences(of: "-", with: "+")
        .replacingOccurrences(of: "_", with: "/")
    let paddedSignature = encodedSignature
        + String(repeating: "=", count: (4 - encodedSignature.count % 4) % 4)
    guard parts.count == 3,
          let signatureData = Data(base64Encoded: paddedSignature),
          let signature = try? P256.Signing.ECDSASignature(rawRepresentation: signatureData),
          key.publicKey.isValidSignature(signature, for: Data("\(parts[0]).\(parts[1])".utf8))
    else {
        fatalError("JWT signature self-test failed")
    }
    print("App Store Connect JWT self-test passed (test-only key)")
} else {
    let environment = ProcessInfo.processInfo.environment
    guard let pem = environment["ASC_PRIVATE_KEY"],
          let keyID = environment["ASC_KEY_ID"],
          let issuerID = environment["ASC_ISSUER_ID"],
          !pem.isEmpty, !keyID.isEmpty, !issuerID.isEmpty
    else {
        fputs("Missing App Store Connect API credentials in environment\n", stderr)
        exit(1)
    }
    let privateKey = try P256.Signing.PrivateKey(pemRepresentation: pem)
    let jwt = try token(privateKey: privateKey, keyID: keyID, issuerID: issuerID)
    var url = URLComponents(string: "https://api.appstoreconnect.apple.com/v1/apps")!
    url.queryItems = [
        URLQueryItem(name: "filter[bundleId]", value: "com.mcursch.MyDayMobile"),
        URLQueryItem(name: "limit", value: "1"),
    ]
    var request = URLRequest(url: url.url!)
    request.setValue("Bearer \(jwt)", forHTTPHeaderField: "Authorization")
    request.timeoutInterval = 30
    let (body, response) = try await URLSession.shared.data(for: request)
    guard let http = response as? HTTPURLResponse else {
        fputs("App Store Connect API did not return an HTTP response\n", stderr)
        exit(1)
    }
    print("App Store Connect API HTTP status: \(http.statusCode)")
    let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
    if (200..<300).contains(http.statusCode) {
        let apps = json?["data"] as? [[String: Any]] ?? []
        print("Matching app records visible to this key: \(apps.count)")
        if apps.isEmpty { exit(1) }
    } else {
        for item in (json?["errors"] as? [[String: Any]] ?? []).prefix(2) {
            let code = item["code"] as? String ?? "unknown"
            let title = item["title"] as? String ?? "unknown"
            print("Apple API error code: \(code); title: \(title)")
        }
        exit(1)
    }
}
