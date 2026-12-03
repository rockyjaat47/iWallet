import Foundation
import SwiftData

enum WalletAppearance: String, CaseIterable, Identifiable {
    case dark, light, system

    var id: Self { self }

    var title: String {
        switch self {
        case .dark: String(localized: "Dark")
        case .light: String(localized: "Light")
        case .system: String(localized: "System")
        }
    }
}

@MainActor
enum WalletConfiguration {
    static let cloudPreferenceKey = "wallet.cloud.enabled"
    static var activeContainer: ModelContainer?
    #if DEBUG
    static let testing = ProcessInfo.processInfo.arguments.contains("--ui-testing")
    #else
    static let testing = false
    #endif

    static var cloudContainer: String? { configuredValue("WalletCloudContainer") }
    static var appGroup: String? { configuredValue("WalletAppGroup") }

    private static func configuredValue(_ key: String) -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              !value.isEmpty, !value.hasPrefix("$(") else { return nil }
        return value
    }

    static func makeContainer(cloud: Bool, inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema([WalletCard.self, WalletOrder.self, RecurringPayment.self, ExpenseEntry.self])
        let database: ModelConfiguration.CloudKitDatabase
        if cloud && !inMemory, let cloudContainer {
            database = .private(cloudContainer)
        } else {
            database = .none
        }
        let configuration = ModelConfiguration(
            "iWallet", schema: schema, isStoredInMemoryOnly: inMemory,
            groupContainer: .none, cloudKitDatabase: database
        )
        return try ModelContainer(for: schema, configurations: [configuration])
    }
}
