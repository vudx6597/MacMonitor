import Foundation
import Security

public struct Signer: Hashable, Sendable {
    /// Signed by Apple itself.
    public var apple = false
    /// Valid signature anchored at Apple (Apple or a Developer ID / App Store developer).
    public var developer = false
    public var notarized = false
    public var team: String?
    public var identifier: String?
    public var cdhash: String?

    public init(apple: Bool = false, developer: Bool = false, notarized: Bool = false,
                team: String? = nil, identifier: String? = nil, cdhash: String? = nil) {
        self.apple = apple; self.developer = developer; self.notarized = notarized
        self.team = team; self.identifier = identifier; self.cdhash = cdhash
    }

    public var summary: String {
        if apple { return "Apple" }
        if developer {
            return (notarized ? L("Đã công chứng") : L("Chưa công chứng")) + (team.map { " · Team " + $0 } ?? "")
        }
        if cdhash != nil { return L("Ký ad-hoc hoặc chữ ký không hợp lệ") }
        return L("Không có chữ ký")
    }
}

/// Reads the code signature of a running process. Nil when it cannot be read.
public func codeSignature(of pid: Int32) -> Signer? {
    var code: SecCode?
    let attrs = [kSecGuestAttributePid as String: NSNumber(value: pid)] as CFDictionary
    guard SecCodeCopyGuestWithAttributes(nil, attrs, [], &code) == errSecSuccess, let code else { return nil }
    func satisfies(_ text: String) -> Bool {
        var rule: SecRequirement?
        guard SecRequirementCreateWithString(text as CFString, [], &rule) == errSecSuccess, let rule else { return false }
        return SecCodeCheckValidity(code, [], rule) == errSecSuccess
    }
    var s = Signer()
    s.apple = satisfies("anchor apple")
    s.developer = s.apple || satisfies("anchor apple generic")
    s.notarized = s.apple || (s.developer && satisfies("notarized"))
    var staticCode: SecStaticCode?
    if SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode {
        var info: CFDictionary?
        if SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
           let dict = info as? [String: Any] {
            s.team = dict[kSecCodeInfoTeamIdentifier as String] as? String
            s.identifier = dict[kSecCodeInfoIdentifier as String] as? String
            if let hash = dict[kSecCodeInfoUnique as String] as? Data {
                s.cdhash = hash.map { String(format: "%02x", $0) }.joined()
            }
        }
    }
    return s
}
