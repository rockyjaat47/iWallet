import SwiftData
import SwiftUI

@MainActor
enum SampleData {
    static func container() throws -> ModelContainer {
        let container = try WalletConfiguration.makeContainer(cloud: false, inMemory: true)
        let context = container.mainContext

        let climbing = WalletCard(title: "Summit Club", type: .membership)
        climbing.issuer = "Summit Climbing"
        climbing.programName = "Summit Plus"
        climbing.memberName = "Morgan Lee"
        climbing.status = "Active"
        climbing.expiryDate = Calendar.current.date(byAdding: .month, value: 6, to: .now)
        climbing.theme = .ocean
        climbing.design = .contour
        climbing.categoryName = "Fitness"
        climbing.sortOrder = 0

        let coffee = WalletCard(title: "Daybreak Coffee", type: .loyalty)
        coffee.issuer = "Daybreak Coffee"
        coffee.status = "Gold Tier"
        coffee.theme = .forest
        coffee.design = .satin
        coffee.categoryName = "Shopping"
        coffee.sortOrder = 1

        let museum = WalletCard(title: "Fieldwork Museum", type: .ticket)
        museum.issuer = "Fieldwork Museum"
        museum.theme = .ember
        museum.design = .minimal
        museum.categoryName = "Entertainment"
        museum.sortOrder = 2

        [climbing, coffee, museum].forEach { context.insert($0) }
        try context.save()
        return container
    }
}

#Preview("Wallet with sample cards") {
    if let container = try? SampleData.container() {
        WalletHomeView { _ in }
            .modelContainer(container)
            .environment(WalletSecurity(testing: true))
            .preferredColorScheme(.dark)
    } else {
        ContentUnavailableView("Couldn’t Load Preview", systemImage: "externaldrive")
    }
}
