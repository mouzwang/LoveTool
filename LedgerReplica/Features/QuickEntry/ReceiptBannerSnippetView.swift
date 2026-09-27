import SwiftUI

struct ReceiptBannerSnippetView: View {
    let amountFormatted: String
    let accountName: String
    let accountSymbol: String
    let categoryName: String
    let merchantName: String?
    let isConfirmed: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header: Status indicator
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: isConfirmed ? "checkmark.circle.fill" : "sparkles")
                        .foregroundStyle(isConfirmed ? AppTheme.income : AppTheme.blue)
                        .font(.system(size: 14, weight: .bold))
                    Text(isConfirmed ? "已成功记账" : "智能识别到账单")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if let merchant = merchantName, !merchant.isEmpty {
                    Text(merchant)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            // Main Info: Amount & Category
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("¥")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.expense)
                Text(amountFormatted)
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.expense)

                Spacer()

                // Category Badge
                HStack(spacing: 4) {
                    Image(systemName: categorySymbol)
                        .font(.system(size: 12, weight: .medium))
                    Text(categoryName)
                        .font(.system(size: 13, weight: .medium))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color(uiColor: .secondarySystemGroupedBackground))
                .clipShape(Capsule())
                .overlay(Capsule().stroke(Color.gray.opacity(0.2), lineWidth: 1))
            }

            // Sub info: Account
            HStack(spacing: 6) {
                Image(systemName: accountSymbol.isEmpty ? "creditcard.fill" : accountSymbol)
                    .font(.system(size: 12))
                    .foregroundStyle(AppTheme.blue)

                Text(accountName)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.primary)

                Spacer()

                if !isConfirmed {
                    Text("点击确认即可入账")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(.ultraThinMaterial)
        )
    }

    private var categorySymbol: String {
        switch categoryName {
        case "餐饮": return "fork.knife"
        case "交通": return "car.fill"
        case "购物": return "bag.fill"
        case "日用": return "house.fill"
        case "娱乐": return "gamecontroller.fill"
        case "医疗": return "cross.fill"
        default: return "tag.fill"
        }
    }
}
