import CryptoKit
import Foundation
import LocalAuthentication
import Security

/// Private host configuration. Only `source` is passed to widget scripts.
/// Each save/credential rotation gets a fresh ID and a new Keychain account.
struct WorkshopInstanceModelBinding: Codable, Equatable, Sendable {
    let id: UUID
    let instanceID: UUID
    let endpoint: String
    let model: String

    private static let keychainService = "com.cliperx.widget-instance-model"
    private enum CodingKeys: String, CodingKey { case id, instanceID, endpoint, model }
    private struct Key: CodingKey {
        let stringValue: String
        let intValue: Int? = nil
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
    }

    /// Metadata-only construction also validates decoded private configuration.
    /// It creates no credential and performs no network request.
    init(id: UUID, instanceID: UUID, endpoint: String, model: String) throws {
        let endpoint = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard endpoint.utf8.count <= 2048 else { throw WorkshopError.invalid("模型接口地址过长。") }
        do { _ = try WorkshopModelConfiguration.compatibleURL(endpoint: endpoint, model: model) }
        catch { throw WorkshopError.invalid("请为此组件填写有效模型和 HTTPS 接口地址；本机接口可使用 localhost HTTP。") }
        self.id = id
        self.instanceID = instanceID
        self.endpoint = endpoint
        self.model = model
    }

    init(from decoder: Decoder) throws {
        let keys = try decoder.container(keyedBy: Key.self).allKeys.map(\.stringValue)
        guard keys.allSatisfy({ CodingKeys(rawValue: $0) != nil }) else {
            throw WorkshopError.invalid("实例模型配置不能包含密钥或未知字段。")
        }
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(id: values.decode(UUID.self, forKey: .id), instanceID: values.decode(UUID.self, forKey: .instanceID),
                      endpoint: values.decode(String.self, forKey: .endpoint), model: values.decode(String.self, forKey: .model))
    }

    var sourceID: String {
        let identity = id.uuidString.lowercased() + "\0" + instanceID.uuidString.lowercased() + "\0" + endpoint + "\0" + model
        let digest = SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
        return "instance_compatible_" + digest
    }

    var source: WorkshopModelSource {
        let local = ["localhost", "127.0.0.1", "::1", "[::1]"].contains(URL(string: endpoint)?.host?.lowercased() ?? "")
        return .init(id: sourceID, name: local ? "此组件的本机模型" : "此组件的兼容模型", execution: local ? "local" : "network")
    }

    /// Add a fresh credential first. The caller must persist the new binding
    /// before retiring its previous binding, and remove this one on save failure.
    static func make(instanceID: UUID, endpoint: String, model: String, apiKey: String) throws -> Self {
        let binding = try Self(id: UUID(), instanceID: instanceID, endpoint: endpoint, model: model)
        let secret = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard secret.utf8.count <= 8192, !secret.contains(where: \.isWhitespace),
              secret.unicodeScalars.allSatisfy({ $0.value >= 0x20 && $0.value != 0x7f }) else {
            throw WorkshopError.invalid("模型密钥格式无效。")
        }
        var attributes = binding.credentialQuery
        attributes[kSecValueData as String] = Data(secret.utf8)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        // Never delete/update a previous account while preparing a replacement.
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else { throw WorkshopError.invalid("实例模型密钥保存失败（\(status)）。") }
        return binding
    }

    /// Factory is metadata-only. The credential is read only when the authorized
    /// generator actually executes; configuration/input are then immutable snapshots.
    func generator(for request: WorkshopModelRequest) throws -> WorkshopModelRequestCoordinator.Generator {
        guard request.sourceID == sourceID else { throw WorkshopModelFailure.sourceChanged }
        _ = try WorkshopModelRequest.decode(String(decoding: JSONEncoder().encode(request), as: UTF8.self))
        let binding = self
        return {
            try Task.checkCancellation()
            let configuration = WorkshopModelConfiguration(provider: "compatible", endpoint: binding.endpoint,
                                                           model: binding.model, secret: try binding.credential())
            return try await configuration.generate(action: .custom, input: request.input, instruction: request.instruction)
        }
    }

    func removeCredential() throws {
        let status = SecItemDelete(credentialQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw WorkshopError.invalid("实例模型密钥清理失败（\(status)）。")
        }
    }

    private var credentialQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: Self.keychainService,
         kSecAttrAccount as String: instanceID.uuidString.lowercased() + ":" + id.uuidString.lowercased()]
    }

    private func credential() throws -> String {
        var query = credentialQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        let authentication = LAContext()
        authentication.interactionNotAllowed = true
        query[kSecUseAuthenticationContext as String] = authentication
        var value: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &value)
        guard status == errSecSuccess, let data = value as? Data, data.count <= 8192,
              let secret = String(data: data, encoding: .utf8) else { throw WorkshopModelFailure.unavailable }
        return secret
    }
}
