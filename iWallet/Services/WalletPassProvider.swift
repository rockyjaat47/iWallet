import PassKit

/// A provider can fetch a signed .pkpass from an issuer or a pass-signing service.
protocol WalletPassProvider {
    func signedPassData(for cardID: UUID) async throws -> Data
}

enum WalletPassPresentation {
    @MainActor
    static func controller(for cardID: UUID, provider: any WalletPassProvider) async throws -> PKAddPassesViewController? {
        let data = try await provider.signedPassData(for: cardID)
        return try PKAddPassesViewController(pass: PKPass(data: data))
    }
}
