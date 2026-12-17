// Grand Line - native macOS app.
//
// Verifying the ID token a Google sign-in returns, for the app lock
// (`fm/grandline-google-signin-lock`). See `GoogleSignInFlow.swift`'s header
// for the flow this is step 5 of.
//
// The token comes straight from Google's token endpoint over TLS, so OpenID
// Connect would allow skipping the signature check. The lock checks it anyway
// (the approved design asks for it), because it is the one thing that ties
// the account ID it pins to Google rather than to whatever answered on the
// token endpoint's address.
//
// ## What is checked, in order
//
// 1. Three base64url segments, a JSON header with `alg` RS256 and a `kid`.
// 2. The RS256 signature, against the key with that `kid` in Google's
//    published JWKS (`GoogleSignInEndpoints.keys`), fetched for this sign-in.
// 3. `iss` is one of Google's two issuers.
// 4. `aud` is this app's client ID (and `azp` too, when `aud` is a list).
// 5. `exp` is in the future and `iat` is not more than five minutes ahead.
// 6. `email_verified` is true and there is an `email` and a `sub`.
// 7. `nonce` is the one this attempt sent.
//
// The caller then compares `sub` with the pinned account. The token itself is
// never stored: `verify` returns only the account ID and the address.
//
// ## The RSA key, with no dependency
//
// A JWKS key is a modulus and an exponent. `SecKeyCreateWithData` takes an
// RSA public key as PKCS#1 DER (`SEQUENCE { INTEGER n, INTEGER e }`), so
// `derRSAPublicKey` writes that sequence and the Security framework does the
// verification (`rsaSignatureMessagePKCS1v15SHA256`, which is RS256).

import Foundation
import Security

/// Why an ID token was refused. Each one keeps the app locked.
enum GoogleIDTokenRejection: Error, Sendable, Equatable {
    case malformed
    case unsupportedAlgorithm(String)
    case unknownKey
    case badSignature
    case wrongIssuer
    case wrongAudience
    case expired
    case issuedInTheFuture
    case emailNotVerified
    case nonceMismatch
    case missingClaims
}

enum GoogleIDToken {

    /// How far ahead of this Mac's clock `iat` may be. Clocks drift, and a
    /// token Google minted a minute "in the future" is still Google's.
    static let allowedClockSkew: TimeInterval = 5 * 60

    /// Verifies `token` and returns the account it names.
    ///
    /// - Parameters:
    ///   - keys: Google's JWKS document, as fetched.
    ///   - clientID: this app's client ID, which `aud` must equal.
    ///   - issuers: the accepted `iss` values.
    ///   - nonce: the nonce this attempt sent.
    ///   - now: the clock, injectable so a suite can test expiry.
    static func verify(_ token: String, keys: Data, clientID: String, issuers: Set<String>,
                       nonce: String, now: Date) -> Result<GoogleIdentity, GoogleIDTokenRejection> {
        let parts = token.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3,
              let headerData = GoogleSignInFlow.decodeBase64URL(parts[0]),
              let claimsData = GoogleSignInFlow.decodeBase64URL(parts[1]),
              let signature = GoogleSignInFlow.decodeBase64URL(parts[2]),
              let header = (try? JSONSerialization.jsonObject(with: headerData)) as? [String: Any],
              let claims = (try? JSONSerialization.jsonObject(with: claimsData)) as? [String: Any] else {
            return .failure(.malformed)
        }
        let algorithm = header["alg"] as? String ?? ""
        guard algorithm == "RS256" else { return .failure(.unsupportedAlgorithm(algorithm)) }
        guard let kid = header["kid"] as? String, let key = publicKey(kid: kid, jwks: keys) else {
            return .failure(.unknownKey)
        }
        let signingInput = Data("\(parts[0]).\(parts[1])".utf8)
        guard verifySignature(signingInput, signature: signature, key: key) else { return .failure(.badSignature) }

        guard let issuer = claims["iss"] as? String, issuers.contains(issuer) else { return .failure(.wrongIssuer) }
        guard audienceMatches(claims, clientID: clientID) else { return .failure(.wrongAudience) }
        guard let expiry = number(claims["exp"]), now.timeIntervalSince1970 < expiry else { return .failure(.expired) }
        if let issued = number(claims["iat"]), issued > now.timeIntervalSince1970 + allowedClockSkew {
            return .failure(.issuedInTheFuture)
        }
        guard let subject = claims["sub"] as? String, !subject.isEmpty,
              let email = claims["email"] as? String, !email.isEmpty else { return .failure(.missingClaims) }
        guard isTrue(claims["email_verified"]) else { return .failure(.emailNotVerified) }
        guard claims["nonce"] as? String == nonce else { return .failure(.nonceMismatch) }
        return .success(GoogleIdentity(subject: subject, email: email))
    }

    /// `aud` as Google sends it (a string), or as OpenID Connect allows it
    /// (a list, in which case `azp` must be this client too).
    private static func audienceMatches(_ claims: [String: Any], clientID: String) -> Bool {
        if let audience = claims["aud"] as? String { return audience == clientID }
        if let audiences = claims["aud"] as? [String] {
            return audiences.contains(clientID) && claims["azp"] as? String == clientID
        }
        return false
    }

    /// A JSON number, or a number sent as a string.
    private static func number(_ value: Any?) -> TimeInterval? {
        if let number = value as? NSNumber { return number.doubleValue }
        if let text = value as? String { return TimeInterval(text) }
        return nil
    }

    /// `true`, or the string `"true"`, which Google has sent for this claim.
    private static func isTrue(_ value: Any?) -> Bool {
        if let flag = value as? Bool { return flag }
        if let text = value as? String { return text.lowercased() == "true" }
        return false
    }

    // MARK: Keys

    /// The RSA public key with `kid` in a JWKS document, or `nil`.
    static func publicKey(kid: String, jwks: Data) -> SecKey? {
        guard let object = (try? JSONSerialization.jsonObject(with: jwks)) as? [String: Any],
              let keys = object["keys"] as? [[String: Any]],
              let entry = keys.first(where: { $0["kid"] as? String == kid }),
              entry["kty"] as? String == "RSA",
              let n = (entry["n"] as? String).flatMap(GoogleSignInFlow.decodeBase64URL),
              let e = (entry["e"] as? String).flatMap(GoogleSignInFlow.decodeBase64URL) else { return nil }
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPublic,
        ]
        return SecKeyCreateWithData(derRSAPublicKey(modulus: n, exponent: e) as CFData,
                                    attributes as CFDictionary, nil)
    }

    static func verifySignature(_ input: Data, signature: Data, key: SecKey) -> Bool {
        SecKeyVerifySignature(key, .rsaSignatureMessagePKCS1v15SHA256, input as CFData, signature as CFData, nil)
    }

    /// PKCS#1 `RSAPublicKey ::= SEQUENCE { modulus INTEGER, publicExponent INTEGER }`.
    static func derRSAPublicKey(modulus: Data, exponent: Data) -> Data {
        der(tag: 0x30, der(tag: 0x02, unsignedInteger(modulus)) + der(tag: 0x02, unsignedInteger(exponent)))
    }

    /// A DER INTEGER's content for an unsigned big-endian number: leading
    /// zeros dropped, and one put back when the top bit would read negative.
    private static func unsignedInteger(_ bytes: Data) -> Data {
        var trimmed = Data(bytes.drop(while: { $0 == 0 }))
        if trimmed.isEmpty { trimmed = Data([0]) }
        if let first = trimmed.first, first & 0x80 != 0 { trimmed.insert(0, at: 0) }
        return trimmed
    }

    private static func der(tag: UInt8, _ content: Data) -> Data {
        var out = Data([tag])
        let count = content.count
        if count < 0x80 {
            out.append(UInt8(count))
        } else {
            var length = count
            var lengthBytes: [UInt8] = []
            while length > 0 {
                lengthBytes.insert(UInt8(length & 0xFF), at: 0)
                length >>= 8
            }
            out.append(0x80 | UInt8(lengthBytes.count))
            out.append(contentsOf: lengthBytes)
        }
        out.append(content)
        return out
    }
}
