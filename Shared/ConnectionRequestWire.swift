import Foundation

/// Wire-compatible with the Windows receiver and the headless build branch.
enum ConnectionRequestWire {
    static let serviceType = "_od-sender._tcp"
    static let requestLength = 36

    static func installID(from data: Data) -> String? {
        guard data.count == requestLength,
              let value = String(data: data, encoding: .utf8),
              UUID(uuidString: value) != nil else { return nil }
        // Keep the advertised spelling: the sender matches the TXT id exactly.
        return value
    }

    static func request(installID: String) -> Data? {
        let data = Data(installID.utf8)
        return self.installID(from: data) == nil ? nil : data
    }

    static func reply(accepted: Bool) -> Data {
        Data((accepted ? "OK" : "NO").utf8)
    }
}
