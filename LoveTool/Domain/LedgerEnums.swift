import Foundation

enum EntryKind: String, CaseIterable, Codable, Identifiable {
    case expense
    case income
    case transfer
    case refund
    case adjustment

    var id: String { rawValue }

    var title: String {
        switch self {
        case .expense: "支出"
        case .income: "收入"
        case .transfer: "转账"
        case .refund: "退款"
        case .adjustment: "调整"
        }
    }
}

enum EntryStatus: String, Codable {
    case draft
    case confirmed
    case voided
}

enum AccountKind: String, Codable, CaseIterable {
    case cash
    case debitCard
    case creditCard
    case mobileWallet
    case investment
    case savings
    case custom
}

enum AccountGroup: String, Codable, CaseIterable, Identifiable {
    case funds
    case credit
    case recharge
    case investment
    case receivable
    case payable

    var id: String { rawValue }

    var title: String {
        switch self {
        case .funds: "资金账户"
        case .credit: "信用账户"
        case .recharge: "充值账户"
        case .investment: "理财账户"
        case .receivable: "应收账户"
        case .payable: "应付账户"
        }
    }

    var balancePrefix: String {
        switch self {
        case .funds, .recharge: "余额"
        case .credit, .payable: "欠款"
        case .investment: "市值"
        case .receivable: "待收"
        }
    }

    static func recommended(name: String, typeName: String = "") -> AccountGroup {
        // Only the public account-type catalog and generic keywords determine defaults.
        if let option = AccountTypeOption.all.first(where: { $0.name == typeName || $0.name == name }) {
            return option.group
        }

        let value = "\(typeName) \(name)".lowercased()
        if value.contains("储蓄卡") || value.contains("借记卡") { return .funds }
        if value.contains("应收") || value.contains("借出") { return .receivable }
        if value.contains("应付") || value.contains("借入") || value.contains("房贷") { return .payable }
        if value.contains("信用") || value.contains("花呗") || value.contains("月付") || value.contains("白条") || value.contains("贷款") { return .credit }
        if value.contains("充值") || value.contains("饭卡") || value.contains("公交卡") || value.contains("会员卡") { return .recharge }
        if value.contains("保险") || value.contains("人寿") || value.contains("重疾") || value.contains("养老金") || value.contains("公积金") || value.contains("基金") || value.contains("股票") || value.contains("定期") || value.contains("投资") || value.contains("理财") || value.contains("网商") { return .investment }
        return .funds
    }
}

enum AccountGroupStore {
    private static let defaultsKey = "lovetool.account-group-values.v1"
    private static let cacheLock = NSLock()
    private static var cachedStandardValues: [String: String]?

    static func rawValue(for accountID: UUID, defaults: UserDefaults = .standard) -> String? {
        guard defaults === UserDefaults.standard else {
            return (defaults.dictionary(forKey: defaultsKey) as? [String: String])?[accountID.uuidString]
        }

        cacheLock.lock()
        defer { cacheLock.unlock() }
        if cachedStandardValues == nil {
            cachedStandardValues = (defaults.dictionary(forKey: defaultsKey) as? [String: String]) ?? [:]
        }
        return cachedStandardValues?[accountID.uuidString]
    }

    static func set(_ rawValue: String?, for accountID: UUID, defaults: UserDefaults = .standard) {
        let key = accountID.uuidString
        cacheLock.withLock {
            let isStandard = defaults === UserDefaults.standard
            var values = (isStandard ? cachedStandardValues : nil)
                ?? (defaults.dictionary(forKey: defaultsKey) as? [String: String])
                ?? [:]
            if isStandard && cachedStandardValues == nil { cachedStandardValues = values }
            guard values[key] != rawValue else { return }
            values[key] = rawValue
            if isStandard { cachedStandardValues = values }
            defaults.set(values, forKey: defaultsKey)
        }
    }

    /// Tests and store resets can invalidate the process-local snapshot without touching persisted values.
    static func invalidateCache() {
        cacheLock.lock()
        cachedStandardValues = nil
        cacheLock.unlock()
    }
}

struct AccountTypeOption: Identifiable, Hashable {
    let id: String
    let name: String
    let kind: AccountKind
    let group: AccountGroup
    let systemSymbol: String
    let colorHex: String
    let brandAssetName: String?
    let needsBankSelection: Bool

    init(id: String, name: String, kind: AccountKind, group: AccountGroup, systemSymbol: String, colorHex: String, brandAssetName: String? = nil, needsBankSelection: Bool = false) {
        self.id = id
        self.name = name
        self.kind = kind
        self.group = group
        self.systemSymbol = systemSymbol
        self.colorHex = colorHex
        // Every first-level type uses its matching bundled icon. Bank-specific
        // assets are still selected separately on the debit/credit card flow.
        self.brandAssetName = "account-type-\(id)"
        self.needsBankSelection = needsBankSelection
    }

    static let all: [AccountTypeOption] = [
        // === 资金账户 ===
        .init(id: "cash-wallet", name: "现金钱包", kind: .cash, group: .funds, systemSymbol: "wallet.pass", colorHex: "F6B51F"),
        .init(id: "debit-card", name: "储蓄卡", kind: .debitCard, group: .funds, systemSymbol: "building.columns", colorHex: "4C7DF0", needsBankSelection: true),
        .init(id: "alipay", name: "支付宝", kind: .mobileWallet, group: .funds, systemSymbol: "iphone", colorHex: "1677FF", brandAssetName: "brand-alipay"),
        .init(id: "alipay-yuebao", name: "余额宝", kind: .mobileWallet, group: .funds, systemSymbol: "banknote", colorHex: "1677FF", brandAssetName: "brand-yuebao"),
        .init(id: "alipay-yulibao", name: "余利宝", kind: .mobileWallet, group: .funds, systemSymbol: "banknote", colorHex: "1677FF", brandAssetName: "brand-yulibao"),
        .init(id: "alipay-xiaohebao", name: "小荷包", kind: .mobileWallet, group: .funds, systemSymbol: "piggybank", colorHex: "1677FF", brandAssetName: "brand-xiaohebao"),
        .init(id: "ant-fortune", name: "蚂蚁财富", kind: .mobileWallet, group: .funds, systemSymbol: "chart.pie", colorHex: "1677FF", brandAssetName: "brand-antfortune"),
        .init(id: "wechat", name: "微信钱包", kind: .mobileWallet, group: .funds, systemSymbol: "message", colorHex: "20BE63", brandAssetName: "brand-wechat"),
        .init(id: "wechat-lingqiantong", name: "微信零钱通", kind: .mobileWallet, group: .funds, systemSymbol: "banknote", colorHex: "20BE63", brandAssetName: "brand-wechat"),
        .init(id: "tencent-lc", name: "腾讯理财通", kind: .mobileWallet, group: .funds, systemSymbol: "chart.pie", colorHex: "1A6EE0"),
        .init(id: "qq-wallet", name: "QQ钱包", kind: .mobileWallet, group: .funds, systemSymbol: "message", colorHex: "12B7F5", brandAssetName: "brand-qq"),
        .init(id: "douyin-wallet", name: "抖音钱包", kind: .mobileWallet, group: .funds, systemSymbol: "wallet.pass", colorHex: "000000", brandAssetName: "brand-douyin"),
        .init(id: "duoduo-wallet", name: "多多钱包", kind: .mobileWallet, group: .funds, systemSymbol: "wallet.pass", colorHex: "F94B18"),
        .init(id: "meituan-wallet", name: "美团钱包", kind: .mobileWallet, group: .funds, systemSymbol: "wallet.pass", colorHex: "FFC300", brandAssetName: "brand-meituan"),
        .init(id: "eleme-wallet", name: "饿了么钱包", kind: .mobileWallet, group: .funds, systemSymbol: "wallet.pass", colorHex: "0097FF", brandAssetName: "brand-eleme"),
        .init(id: "fliggy-wallet", name: "飞猪钱包", kind: .mobileWallet, group: .funds, systemSymbol: "wallet.pass", colorHex: "FF6B00"),
        .init(id: "macau-wallet", name: "澳门钱包", kind: .mobileWallet, group: .funds, systemSymbol: "wallet.pass", colorHex: "0073E6"),
        .init(id: "digital-rmb", name: "数字人民币", kind: .mobileWallet, group: .funds, systemSymbol: "banknote", colorHex: "C8102E"),
        .init(id: "jd-finance", name: "京东金融", kind: .mobileWallet, group: .funds, systemSymbol: "wallet.pass", colorHex: "E32119", brandAssetName: "brand-jd"),
        .init(id: "jd-xiaojinku", name: "京东小金库", kind: .mobileWallet, group: .funds, systemSymbol: "banknote", colorHex: "E32119"),
        .init(id: "unionpay", name: "云闪付", kind: .mobileWallet, group: .funds, systemSymbol: "creditcard", colorHex: "E60012", brandAssetName: "brand-unionpay"),
        .init(id: "line-pay", name: "LINE Pay", kind: .mobileWallet, group: .funds, systemSymbol: "creditcard", colorHex: "06C755"),
        .init(id: "paypay", name: "PayPay", kind: .mobileWallet, group: .funds, systemSymbol: "creditcard", colorHex: "FF4D00"),
        .init(id: "paypal", name: "PayPal", kind: .mobileWallet, group: .funds, systemSymbol: "creditcard", colorHex: "003087", brandAssetName: "brand-paypal"),
        .init(id: "payme", name: "PayMe", kind: .mobileWallet, group: .funds, systemSymbol: "creditcard", colorHex: "00B9F1"),
        .init(id: "paga", name: "Paga", kind: .mobileWallet, group: .funds, systemSymbol: "creditcard", colorHex: "F59E0B"),
        .init(id: "chipper", name: "Chipper Cash", kind: .mobileWallet, group: .funds, systemSymbol: "creditcard", colorHex: "00C244"),
        .init(id: "youtrip", name: "YouTrip", kind: .mobileWallet, group: .funds, systemSymbol: "creditcard", colorHex: "00B0B9"),
        .init(id: "tng-ewallet", name: "TNG eWallet", kind: .mobileWallet, group: .funds, systemSymbol: "creditcard", colorHex: "0078D4"),
        .init(id: "usetimon", name: "UseTimon", kind: .mobileWallet, group: .funds, systemSymbol: "creditcard", colorHex: "FF6B00"),
        .init(id: "provident-fund", name: "公积金", kind: .custom, group: .funds, systemSymbol: "house.fill", colorHex: "4C7DF0"),
        .init(id: "medical-card", name: "医保卡", kind: .custom, group: .funds, systemSymbol: "cross.case.fill", colorHex: "4CAF50"),
        .init(id: "pension", name: "养老金", kind: .custom, group: .funds, systemSymbol: "figure.arms.open", colorHex: "FF9800"),
        .init(id: "passbook", name: "存折", kind: .savings, group: .funds, systemSymbol: "book.closed.fill", colorHex: "8B4513"),
        .init(id: "other-funds", name: "其他资产", kind: .custom, group: .funds, systemSymbol: "wallet.pass", colorHex: "F6B51F"),
        // === 信用账户 ===
        .init(id: "credit-card", name: "信用卡", kind: .creditCard, group: .credit, systemSymbol: "creditcard", colorHex: "E34B4B", needsBankSelection: true),
        .init(id: "loan", name: "贷款", kind: .creditCard, group: .credit, systemSymbol: "building.columns", colorHex: "55585E"),
        .init(id: "huabei", name: "蚂蚁花呗", kind: .creditCard, group: .credit, systemSymbol: "creditcard", colorHex: "1677FF", brandAssetName: "brand-huabei"),
        .init(id: "jd-baitiao", name: "京东白条", kind: .creditCard, group: .credit, systemSymbol: "creditcard", colorHex: "E32119", brandAssetName: "brand-jd"),
        .init(id: "jd-jintiao", name: "京东金条", kind: .creditCard, group: .credit, systemSymbol: "creditcard", colorHex: "E32119"),
        .init(id: "jiebei", name: "借呗", kind: .creditCard, group: .credit, systemSymbol: "creditcard", colorHex: "1677FF"),
        .init(id: "weilidai", name: "微粒贷", kind: .creditCard, group: .credit, systemSymbol: "creditcard", colorHex: "20BE63"),
        .init(id: "meituan-borrow", name: "美团借钱", kind: .creditCard, group: .credit, systemSymbol: "creditcard", colorHex: "FFC300"),
        .init(id: "meituan-monthly", name: "美团月付", kind: .creditCard, group: .credit, systemSymbol: "calendar", colorHex: "FFC300"),
        .init(id: "douyin-fangxinjie", name: "抖音放心借", kind: .creditCard, group: .credit, systemSymbol: "creditcard", colorHex: "000000"),
        .init(id: "douyin-monthly", name: "抖音月付", kind: .creditCard, group: .credit, systemSymbol: "calendar", colorHex: "000000"),
        .init(id: "wechat-fenfu", name: "微信分付", kind: .creditCard, group: .credit, systemSymbol: "creditcard", colorHex: "20BE63"),
        .init(id: "reserve-fund", name: "备用金", kind: .creditCard, group: .credit, systemSymbol: "creditcard", colorHex: "FF9800"),
        .init(id: "family-account", name: "亲情账户", kind: .creditCard, group: .credit, systemSymbol: "person.2.fill", colorHex: "1677FF"),
        .init(id: "other-credit", name: "其他信用", kind: .creditCard, group: .credit, systemSymbol: "creditcard", colorHex: "E34B4B"),
        // === 充值账户 ===
        .init(id: "transit-card", name: "公交卡", kind: .custom, group: .recharge, systemSymbol: "bus.fill", colorHex: "4C7DF0"),
        .init(id: "meal-card", name: "饭卡", kind: .custom, group: .recharge, systemSymbol: "fork.knife", colorHex: "F6B51F"),
        .init(id: "phone-bill", name: "话费", kind: .custom, group: .recharge, systemSymbol: "phone.fill", colorHex: "4CAF50"),
        .init(id: "vip-card", name: "会员卡", kind: .custom, group: .recharge, systemSymbol: "star.circle.fill", colorHex: "9C27B0"),
        .init(id: "gas-card", name: "加油卡", kind: .custom, group: .recharge, systemSymbol: "fuelpump.fill", colorHex: "FF5722"),
        .init(id: "deposit", name: "押金", kind: .custom, group: .recharge, systemSymbol: "lock.fill", colorHex: "607D8B"),
        .init(id: "apple-id", name: "Apple ID", kind: .custom, group: .recharge, systemSymbol: "apple.logo", colorHex: "333333"),
        .init(id: "octopus", name: "八达通", kind: .custom, group: .recharge, systemSymbol: "creditcard", colorHex: "D32F2F"),
        .init(id: "macau-pass", name: "澳门通", kind: .custom, group: .recharge, systemSymbol: "creditcard", colorHex: "0073E6"),
        .init(id: "suica", name: "Suica", kind: .custom, group: .recharge, systemSymbol: "creditcard", colorHex: "009E60"),
        .init(id: "icoca", name: "ICOCA", kind: .custom, group: .recharge, systemSymbol: "creditcard", colorHex: "008B8B"),
        .init(id: "pasmo", name: "PASMO", kind: .custom, group: .recharge, systemSymbol: "creditcard", colorHex: "0080FF"),
        .init(id: "wowpass", name: "WOWPASS", kind: .custom, group: .recharge, systemSymbol: "creditcard", colorHex: "E91E63"),
        .init(id: "tmoney", name: "Tmoney", kind: .custom, group: .recharge, systemSymbol: "creditcard", colorHex: "0066CC"),
        .init(id: "tmall-super", name: "天猫超市卡", kind: .custom, group: .recharge, systemSymbol: "giftcard", colorHex: "FF0036"),
        .init(id: "jd-super", name: "京东超市卡", kind: .custom, group: .recharge, systemSymbol: "giftcard", colorHex: "E32119"),
        .init(id: "jd-card", name: "京东E卡", kind: .custom, group: .recharge, systemSymbol: "giftcard", colorHex: "E32119"),
        .init(id: "other-recharge", name: "其他充值卡", kind: .custom, group: .recharge, systemSymbol: "rectangle.stack.badge.plus", colorHex: "F6B51F"),
        // === 理财账户 ===
        .init(id: "stock", name: "股票", kind: .investment, group: .investment, systemSymbol: "chart.line.uptrend.xyaxis", colorHex: "E85B51"),
        .init(id: "fund", name: "基金", kind: .investment, group: .investment, systemSymbol: "chart.pie.fill", colorHex: "F4A522"),
        .init(id: "gold", name: "黄金", kind: .investment, group: .investment, systemSymbol: "circle.hexagongrid.fill", colorHex: "D4AF37"),
        .init(id: "insurance", name: "保险", kind: .investment, group: .investment, systemSymbol: "shield.fill", colorHex: "4C7DF0"),
        .init(id: "futures", name: "期货", kind: .investment, group: .investment, systemSymbol: "arrow.triangle.swap", colorHex: "FF6F00"),
        .init(id: "crypto", name: "数字货币", kind: .investment, group: .investment, systemSymbol: "bitcoinsign.circle.fill", colorHex: "F7931A"),
        .init(id: "fixed-deposit", name: "定期存款", kind: .savings, group: .investment, systemSymbol: "vault.fill", colorHex: "2E75D4"),
        .init(id: "other-investment", name: "其它理财", kind: .investment, group: .investment, systemSymbol: "chart.bar.fill", colorHex: "2E75D4"),
        // === 应收账户 ===
        .init(id: "lent", name: "借出", kind: .custom, group: .receivable, systemSymbol: "arrow.up.to.line", colorHex: "45C69B"),
        .init(id: "other-receivable", name: "其他应收", kind: .custom, group: .receivable, systemSymbol: "person.crop.circle.badge.clock", colorHex: "45C69B"),
        // === 应付账户 ===
        .init(id: "borrowed", name: "借入", kind: .custom, group: .payable, systemSymbol: "arrow.down.to.line", colorHex: "55585E"),
        .init(id: "other-payable", name: "其他应付", kind: .custom, group: .payable, systemSymbol: "person.crop.circle.badge.exclamationmark", colorHex: "55585E")
    ]
}

struct BankOption: Identifiable, Hashable {
    let id: String
    let name: String
    let pinyin: String
    let colorHex: String
    let brandAssetName: String?

    init(id: String, name: String, pinyin: String, colorHex: String, brandAssetName: String? = nil) {
        self.id = id
        self.name = name
        self.pinyin = pinyin
        self.colorHex = colorHex
        self.brandAssetName = brandAssetName ?? "bank-\(id)"
    }

    var firstLetter: String {
        let source = pinyin.isEmpty ? name : pinyin
        let latin = source.applyingTransform(.toLatin, reverse: false) ?? source
        let initial = latin
            .folding(options: .diacriticInsensitive, locale: .current)
            .split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "(" })
            .first
            .flatMap { $0.first }
        return initial.map { String($0).uppercased() } ?? "#"
    }

    // Both debit-card and credit-card flows use the same complete bank catalog.
    static let allBanks: [BankOption] = [
        .init(id: "logo-001", name: "中国银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-002", name: "工商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-003", name: "建设银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-004", name: "农业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-005", name: "招商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-006", name: "中信银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-007", name: "交通银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-008", name: "浦发银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-009", name: "光大银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-010", name: "广发银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-011", name: "邮政储蓄银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-012", name: "安徽农信银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-013", name: "安徽舒城农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-014", name: "安徽新安银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-015", name: "安顺市商业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-016", name: "安阳银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-017", name: "鞍山银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-018", name: "澳门发展银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-019", name: "澳门国际银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-020", name: "澳门商业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-021", name: "澳新银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-022", name: "澳洲国民银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-023", name: "巴克莱银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-024", name: "巴西银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-025", name: "百信银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-026", name: "保定银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-027", name: "包商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-028", name: "北京农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-029", name: "北京顺义银座村镇银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-030", name: "北京银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-031", name: "北京中关村银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-032", name: "北欧斯安银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-033", name: "本溪银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-034", name: "比利时银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-035", name: "波士顿银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-036", name: "渤海银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-037", name: "长安银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-038", name: "长城华西银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-039", name: "长春农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-040", name: "长沙银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-041", name: "长治银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-042", name: "沧州融信农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-043", name: "沧州银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-044", name: "常熟农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-045", name: "朝阳银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-046", name: "成都农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-047", name: "成都银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-048", name: "承德银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-049", name: "重庆富民银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-050", name: "重庆农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-051", name: "重庆三峡银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-052", name: "重庆银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-053", name: "创兴银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-054", name: "池州九华农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-055", name: "达州银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-056", name: "大丰银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-057", name: "大华银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-058", name: "大连银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-059", name: "大庆市商业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-060", name: "大同银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-061", name: "大西洋银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-062", name: "大新银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-063", name: "大众银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-064", name: "丹东银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-065", name: "德国商业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-066", name: "德累斯顿银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-067", name: "德意志银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-068", name: "德州银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-069", name: "第一商业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-070", name: "第一夏威夷银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-071", name: "东莞农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-072", name: "东莞银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-073", name: "东亚银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-074", name: "东营银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-075", name: "鄂尔多斯银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-076", name: "法国巴黎银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-077", name: "法国东方汇理银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-078", name: "法国里昂信贷银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-079", name: "法国兴业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-080", name: "发现银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-081", name: "富国银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-082", name: "富融银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-083", name: "菲律宾首都银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-084", name: "丰隆银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-085", name: "佛山农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-086", name: "福建海峡银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-087", name: "抚顺银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-088", name: "阜新银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-089", name: "富邦华一银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-090", name: "富滇银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-091", name: "福建华通银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-092", name: "福建农信银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-093", name: "甘肃农信银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-094", name: "甘肃银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-095", name: "赣州银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-096", name: "高明农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-097", name: "工商银行（美国）", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-098", name: "工商银行（亚洲）", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-099", name: "广东华兴银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-100", name: "广东农信银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-101", name: "广东揭阳农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-102", name: "广东南粤银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-103", name: "广西北部湾银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-104", name: "广西农信银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-105", name: "广州农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-106", name: "广州银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-107", name: "贵安发展村镇银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-108", name: "贵阳银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-109", name: "贵阳农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-110", name: "贵州农信银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-111", name: "贵州银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-112", name: "桂林银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-113", name: "国家开发银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-114", name: "国泰世华银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-115", name: "哈尔滨银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-116", name: "哈里法克斯银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-117", name: "哈密市商业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-118", name: "海南农信银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-119", name: "海南银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-120", name: "邯郸银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-121", name: "韩国产业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-122", name: "韩国国民银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-123", name: "韩国企业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-124", name: "韩国三星银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-125", name: "韩国外换银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-126", name: "韩国银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-127", name: "韩亚银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-128", name: "汉口银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-129", name: "杭州联合银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-130", name: "杭州银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-131", name: "合肥科技农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-132", name: "合作金库银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-133", name: "河北农信银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-134", name: "河北银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-135", name: "河南农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-136", name: "河南农信银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-137", name: "荷兰银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-138", name: "鹤壁银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-139", name: "恒丰银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-140", name: "恒生银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-141", name: "横滨银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-142", name: "衡水银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-143", name: "洪都农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-144", name: "宏利银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-145", name: "湖北农信银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-146", name: "湖北银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-147", name: "湖滨农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-148", name: "湖南华容农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-149", name: "湖南农信银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-150", name: "湖南三湘银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-151", name: "湖南银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-152", name: "湖州市商业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-153", name: "湖州银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-154", name: "葫芦岛银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-155", name: "花旗银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-156", name: "华美银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-157", name: "华南商业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-158", name: "华侨银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-159", name: "华侨永亨银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-160", name: "华商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-161", name: "华夏银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-162", name: "黄河农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-163", name: "汇丰银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-164", name: "汇丰银行（香港）", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-165", name: "徽商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-166", name: "惠州农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-167", name: "集安惠鑫村镇银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-168", name: "吉林九台农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-169", name: "吉林亿联银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-170", name: "吉林银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-171", name: "集友银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-172", name: "济宁银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-173", name: "加拿大帝国商业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-174", name: "加拿大丰业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-175", name: "加拿大皇家银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-176", name: "嘉兴银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-177", name: "建湖农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-178", name: "建设银行（亚洲）", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-179", name: "江门农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-180", name: "江门融合农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-181", name: "江南农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-182", name: "江苏靖江农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-183", name: "江苏句容农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-184", name: "江苏民丰农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-185", name: "江苏农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-186", name: "江苏如皋农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-187", name: "江苏射阳农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-188", name: "江苏泗阳农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-189", name: "江苏苏商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-190", name: "江苏兴化农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-191", name: "江苏扬州农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-192", name: "江苏宜兴农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-193", name: "江苏银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-194", name: "江苏长江商业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-195", name: "江西农信银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-196", name: "江西银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-197", name: "江阴农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-198", name: "交通银行（香港）", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-199", name: "焦作中旅银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-200", name: "焦作市商业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-201", name: "金华银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-202", name: "锦州银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-203", name: "晋城银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-204", name: "晋商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-205", name: "晋中银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-206", name: "景德镇商业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-207", name: "九江银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-208", name: "开封市商业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-209", name: "开泰银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-210", name: "库尔勒银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-211", name: "昆仑银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-212", name: "昆山农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-213", name: "昆士兰银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-214", name: "莱商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-215", name: "蓝海银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-216", name: "兰州银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-217", name: "廊坊银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-218", name: "乐山市商业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-219", name: "立桥银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-220", name: "里索那银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-221", name: "连云港东方农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-222", name: "连线银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-223", name: "联昌银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-224", name: "凉山商业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-225", name: "辽宁农信银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-226", name: "辽宁振兴银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-227", name: "辽沈银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-228", name: "辽阳银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-229", name: "临商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-230", name: "柳州银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-231", name: "龙江银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-232", name: "泸州银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-233", name: "陆丰农信银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-234", name: "路桥农村合作银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-235", name: "栾川农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-236", name: "洛阳银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-237", name: "麦格理银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-238", name: "马鞍山农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-239", name: "马来亚银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-240", name: "蚂蚁银行（澳门）", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-241", name: "蚂蚁银行（香港）", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-242", name: "美国合众银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-243", name: "美国嘉信银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-244", name: "美国银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-245", name: "美国运通银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-246", name: "梅州客商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-247", name: "蒙特利尔银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-248", name: "绵阳商业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-249", name: "民生银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-250", name: "名古屋银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-251", name: "摩根大通银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-252", name: "摩根士丹利国际银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-253", name: "南海农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-254", name: "南京银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-255", name: "南通农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-256", name: "南阳银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-257", name: "南洋商业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-258", name: "内蒙古农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-259", name: "内蒙古银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-260", name: "宁波银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-261", name: "宁波东海银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-262", name: "宁波通商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-263", name: "宁夏银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-264", name: "攀枝花市商业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-265", name: "盘谷银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-266", name: "盘锦银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-267", name: "中国平安", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-268", name: "平安银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-269", name: "平顶山银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-270", name: "浦发硅谷银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-271", name: "齐鲁银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-272", name: "齐商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-273", name: "秦皇岛银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-274", name: "青岛农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-275", name: "青岛银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-276", name: "青海银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-277", name: "清远农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-278", name: "曲靖市商业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-279", name: "泉州银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-280", name: "日照银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-281", name: "瑞典银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-282", name: "瑞士银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-283", name: "瑞穗实业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-284", name: "瑞信银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-285", name: "三和银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-286", name: "三菱日联银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-287", name: "三井住友银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-288", name: "三井住友信托银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-289", name: "桑坦德银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-290", name: "山东农信银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-291", name: "山西农信银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-292", name: "陕西秦农银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-293", name: "陕西农信银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-294", name: "商丘市商业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-295", name: "上海华瑞银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-296", name: "上海农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-297", name: "上海浦东发展银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-298", name: "上海商业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-299", name: "上海银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-300", name: "上饶银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-301", name: "绍兴银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-302", name: "深圳农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-303", name: "深圳商业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-304", name: "盛京银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-305", name: "石嘴山银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-306", name: "顺德农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-307", name: "四川农信银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-308", name: "四川天府银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-309", name: "四川银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-310", name: "苏格兰皇家银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-311", name: "苏州农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-312", name: "苏州银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-313", name: "遂宁银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-314", name: "台湾银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-315", name: "台湾土地银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-316", name: "玉山银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-317", name: "台湾中小企业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-318", name: "台新银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-319", name: "台州银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-320", name: "太仓农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-321", name: "泰安银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-322", name: "泰国汇商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-323", name: "泰京银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-324", name: "泰州农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-325", name: "唐山银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-326", name: "天津滨海农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-327", name: "天津金城银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-328", name: "天津农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-329", name: "天津银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-330", name: "铁岭银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-331", name: "王道银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-332", name: "网商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-333", name: "微众银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-334", name: "威海银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-335", name: "潍坊银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-336", name: "温州民商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-337", name: "温州银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-338", name: "乌海银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-339", name: "乌鲁木齐银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-340", name: "无锡锡商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-341", name: "无锡农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-342", name: "吴江农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-343", name: "芜湖扬子农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-344", name: "武汉农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-345", name: "武汉众邦银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-346", name: "西安银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-347", name: "西太平洋银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-348", name: "西藏银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-349", name: "厦门国际银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-350", name: "厦门银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-351", name: "象象银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-352", name: "萧山农村合作银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-353", name: "新光金控", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-354", name: "新光银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-355", name: "新韩银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-356", name: "新会农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-357", name: "新疆银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-358", name: "新疆汇和银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-359", name: "新疆农信银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-360", name: "新网银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-361", name: "新西兰银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-362", name: "新乡银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-363", name: "新沂农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-364", name: "信阳银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-365", name: "星展银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-366", name: "邢台银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-367", name: "兴业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-368", name: "许昌魏都农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-369", name: "许昌银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-370", name: "雅安市商业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-371", name: "烟台银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-372", name: "阳泉市商业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-373", name: "伊川农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-374", name: "宜宾市商业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-375", name: "鄞州银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-376", name: "印度国家银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-377", name: "营口沿海银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-378", name: "营口银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-379", name: "友利银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-380", name: "余杭农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-381", name: "裕民银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-382", name: "裕信银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-383", name: "元大银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-384", name: "云南红塔银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-385", name: "云南农信银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-386", name: "永丰银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-387", name: "枣庄银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-388", name: "渣打银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-389", name: "渣打银行（香港）", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-390", name: "张家港农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-391", name: "张家口银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-392", name: "彰化商业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-393", name: "招商永隆银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-394", name: "兆丰国际商业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-395", name: "浙江稠州商业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-396", name: "浙江民泰商业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-397", name: "浙江农商联合银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-398", name: "浙江泰隆商业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-399", name: "浙商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-400", name: "正信银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-401", name: "郑州银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-402", name: "中德住房储蓄银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-403", name: "中国进出口银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-404", name: "中国人民银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-405", name: "中国信托银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-406", name: "中国银行（澳门）", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-407", name: "中国银行（香港）", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-408", name: "中华开发工业银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-409", name: "中华邮政银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-410", name: "中山农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-411", name: "中信嘉华银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-412", name: "中信银行（国际）", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-413", name: "中原银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-414", name: "周口银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-415", name: "珠海华润银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-416", name: "珠海农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-417", name: "紫金农商银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-418", name: "自贡银行", pinyin: "", colorHex: "68707C"),
        .init(id: "logo-419", name: "其他银行", pinyin: "", colorHex: "68707C")
    ]

    static var common: [BankOption] {
        Array(allBanks.prefix(11))
    }

    static let groupedByLetter: [(letter: String, banks: [BankOption])] = {
        let groups = Dictionary(grouping: Array(allBanks.dropFirst(common.count))) { $0.firstLetter }
        return groups.map { (letter: $0.key, banks: $0.value) }.sorted { $0.letter < $1.letter }
    }()
}

struct AccountVisualMatch: Equatable, Sendable {
    let systemSymbol: String
    let colorHex: String
    let assetName: String?
}

/// Pure generic bank, wallet, and financial-product icon/color matcher.
/// Contains zero personal account names or identifiers.
enum AccountBrandMatcher {
    static let legacyImportPlaceholderColorHex = "568BFF"
    static let legacyImportPlaceholderSymbols: Set<String> = ["creditcard", "building.columns", "banknote"]

    private static let bankAssetsSortedLongest: [(name: String, asset: String)] = BankOption.allBanks
        .filter { $0.name != "其他银行" }
        .compactMap { bank in bank.brandAssetName.map { (bank.name, $0) } }
        .sorted { $0.name.count > $1.name.count }

    // Common generic Chinese bank abbreviations mapped to existing BankOption asset IDs.
    private static let bankShortAliases: [(keyword: String, asset: String, colorHex: String)] = [
        ("招行", "bank-logo-005", "D92A2A"),
        ("招商", "bank-logo-005", "D92A2A"),
        ("工行", "bank-logo-002", "C7000B"),
        ("工商", "bank-logo-002", "C7000B"),
        ("建行", "bank-logo-003", "0066B3"),
        ("建设", "bank-logo-003", "0066B3"),
        ("农行", "bank-logo-004", "009174"),
        ("农业", "bank-logo-004", "009174"),
        ("交行", "bank-logo-007", "003B8E"),
        ("交通", "bank-logo-007", "003B8E"),
        ("中信", "bank-logo-006", "D7000F"),
        ("浦发", "bank-logo-008", "003A70"),
        ("光大", "bank-logo-009", "6A1B9A"),
        ("广发", "bank-logo-010", "C8102E"),
        ("邮储", "bank-logo-011", "007E3E"),
        ("邮政", "bank-logo-011", "007E3E"),
        ("平安", "bank-logo-268", "FF6600"),
        ("民生", "bank-logo-249", "00A88F"),
        ("兴业", "bank-logo-367", "00468C"),
        ("华夏", "bank-logo-161", "D7000F"),
        ("宁波", "bank-logo-260", "E60012"),
        ("微众", "bank-logo-333", "1E6BB8"),
        ("网商", "bank-logo-332", "1677FF"),
        ("众邦", "bank-logo-345", "1874CD"),
        ("华兴", "bank-logo-099", "005BAC"),
        ("金华", "bank-logo-201", "D89614"),
        ("苏宁", "bank-logo-189", "0072C6"),
        ("苏商", "bank-logo-189", "0072C6"),
        ("杭州", "bank-logo-130", "00A0E9"),
        ("上海", "bank-logo-299", "003B8E"),
        ("北京", "bank-logo-030", "C8102E"),
        ("南京", "bank-logo-254", "C8102E"),
        ("苏州", "bank-logo-312", "008B5A"),
        ("浙商", "bank-logo-399", "C8102E"),
        ("新网", "bank-logo-360", "1677FF"),
        ("百信", "bank-logo-025", "1677FF"),
        ("亿联", "bank-logo-169", "1677FF"),
        ("渤海", "bank-logo-036", "004B8D"),
        ("恒丰", "bank-logo-139", "B8860B"),
        ("汇丰", "bank-logo-163", "DB0011"),
        ("花旗", "bank-logo-155", "003B70"),
        ("渣打", "bank-logo-388", "0072AA"),
        ("东亚", "bank-logo-073", "D7000F"),
        ("江苏", "bank-logo-193", "C8102E"),
        ("广州", "bank-logo-106", "C8102E"),
        ("成都", "bank-logo-047", "D89614"),
        ("重庆", "bank-logo-052", "008B5A"),
        ("厦门", "bank-logo-350", "005BAC"),
        ("长沙", "bank-logo-040", "C8102E"),
        ("青岛", "bank-logo-275", "0066B3"),
        ("温州", "bank-logo-337", "D89614"),
        ("台州", "bank-logo-319", "0066B3"),
        ("绍兴", "bank-logo-301", "005BAC"),
        ("嘉兴", "bank-logo-176", "005BAC"),
        ("湖州", "bank-logo-153", "008B5A"),
        ("中行", "bank-logo-001", "B50026"),
        ("中国", "bank-logo-001", "B50026"),
    ]

    private static let priorityFinancialRules: [(keywords: [String], asset: String, colorHex: String)] = [
        (["人寿", "重疾", "寿险", "财险", "医疗险", "保险"], "account-type-insurance", "4C7DF0"),
        (["养老金"], "account-type-pension", "FF9800"),
        (["公积金"], "account-type-provident-fund", "4C7DF0"),
        (["医保"], "account-type-medical-card", "4CAF50"),
        (["基金"], "account-type-fund", "F4A522"),
        (["股票", "证券"], "account-type-stock", "E85B51"),
        (["黄金"], "account-type-gold", "D4AF37"),
        (["期货"], "account-type-futures", "FF6F00"),
        (["理财通"], "account-type-tencent-lc", "1A6EE0"),
    ]

    private static let walletAndCreditRules: [(keywords: [String], asset: String, colorHex: String)] = [
        (["花呗"], "account-type-huabei", "1677FF"),
        (["借呗"], "account-type-jiebei", "1677FF"),
        (["余额宝"], "account-type-alipay-yuebao", "1677FF"),
        (["余利宝"], "account-type-alipay-yulibao", "1677FF"),
        (["小荷包"], "account-type-alipay-xiaohebao", "1677FF"),
        (["蚂蚁财富"], "account-type-ant-fortune", "1677FF"),
        (["支付宝"], "account-type-alipay", "1677FF"),
        (["零钱通"], "account-type-wechat-lingqiantong", "20BE63"),
        (["微信分付", "分付"], "account-type-wechat-fenfu", "20BE63"),
        (["微信"], "account-type-wechat", "20BE63"),
        (["微粒贷"], "account-type-weilidai", "20BE63"),
        (["京东白条", "白条"], "account-type-jd-baitiao", "E32119"),
        (["京东金条", "金条"], "account-type-jd-jintiao", "E32119"),
        (["京东小金库", "小金库"], "account-type-jd-xiaojinku", "E32119"),
        (["京东金融"], "account-type-jd-finance", "E32119"),
        (["京东超市卡"], "account-type-jd-super", "E32119"),
        (["京东e卡", "京东卡", "e卡"], "account-type-jd-card", "E32119"),
        (["天猫超市卡"], "account-type-tmall-super", "FF0036"),
        (["抖音月付", "抖音/美团月付"], "account-type-douyin-monthly", "000000"),
        (["美团月付", "月付"], "account-type-meituan-monthly", "FFC300"),
        (["放心借"], "account-type-douyin-fangxinjie", "000000"),
        (["抖音"], "account-type-douyin-wallet", "000000"),
        (["美团借钱"], "account-type-meituan-borrow", "FFC300"),
        (["美团"], "account-type-meituan-wallet", "FFC300"),
        (["饿了么"], "account-type-eleme-wallet", "0097FF"),
        (["飞猪"], "account-type-fliggy-wallet", "FF6B00"),
        (["云闪付"], "account-type-unionpay", "E60012"),
        (["qq钱包", "qq"], "account-type-qq-wallet", "12B7F5"),
        (["数字人民币"], "account-type-digital-rmb", "C8102E"),
        (["现金"], "account-type-cash-wallet", "F6B51F"),
        (["公交卡", "交通卡"], "account-type-transit-card", "4C7DF0"),
        (["饭卡"], "account-type-meal-card", "F6B51F"),
        (["话费"], "account-type-phone-bill", "4CAF50"),
        (["会员卡"], "account-type-vip-card", "9C27B0"),
        (["加油卡"], "account-type-gas-card", "FF5722"),
        (["押金"], "account-type-deposit", "607D8B"),
        (["apple id"], "account-type-apple-id", "333333"),
    ]

    static func isLegacyImportPlaceholder(systemSymbol: String, colorHex: String, typeName: String) -> Bool {
        let matchesColor = colorHex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == legacyImportPlaceholderColorHex
        let matchesSymbol = legacyImportPlaceholderSymbols.contains(systemSymbol)
        let matchesGroupType = AccountGroup.allCases.contains { $0.title == typeName }
        return matchesColor && matchesSymbol && matchesGroupType
    }

    static func match(name: String, group: AccountGroup, typeName: String = "") -> AccountVisualMatch {
        let normalized = "\(name)".trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let isDebitLike = normalized.contains("储蓄卡") || normalized.contains("借记卡")

        // 1. Insurance / pension / provident fund / investment products take precedence over bank prefixes.
        for rule in priorityFinancialRules {
            if rule.keywords.contains(where: { normalized.contains($0) }) {
                return AccountVisualMatch(systemSymbol: rule.asset, colorHex: rule.colorHex, assetName: rule.asset)
            }
        }
        if !isDebitLike && normalized.contains("房贷") {
            return AccountVisualMatch(systemSymbol: "account-type-loan", colorHex: "55585E", assetName: "account-type-loan")
        }

        // 2. Payment wallets, credit products, and prepaid cards.
        for rule in walletAndCreditRules {
            if rule.keywords.contains(where: { normalized.contains($0) }) {
                return AccountVisualMatch(systemSymbol: rule.asset, colorHex: rule.colorHex, assetName: rule.asset)
            }
        }

        // 3. Full bank catalog match (longest-first substring), then common generic bank abbreviations.
        for bank in bankAssetsSortedLongest {
            if normalized.contains(bank.name.lowercased()) {
                return AccountVisualMatch(systemSymbol: bank.asset, colorHex: "68707C", assetName: bank.asset)
            }
        }
        for alias in bankShortAliases {
            if normalized.contains(alias.keyword) {
                return AccountVisualMatch(systemSymbol: alias.asset, colorHex: alias.colorHex, assetName: alias.asset)
            }
        }

        // 4. Generic financial product fallbacks before group defaults.
        if normalized.contains("朝朝盈") || normalized.contains("理财") || normalized.contains("投资") {
            return AccountVisualMatch(systemSymbol: "account-type-other-investment", colorHex: "2E75D4", assetName: "account-type-other-investment")
        }
        if normalized.contains("定期") || normalized.contains("定存") {
            return AccountVisualMatch(systemSymbol: "account-type-fixed-deposit", colorHex: "2E75D4", assetName: "account-type-fixed-deposit")
        }
        if normalized.contains("贷款") || normalized.contains("借款") {
            return AccountVisualMatch(systemSymbol: "account-type-loan", colorHex: "55585E", assetName: "account-type-loan")
        }
        if normalized.contains("信用卡") {
            return AccountVisualMatch(systemSymbol: "account-type-credit-card", colorHex: "E34B4B", assetName: "account-type-credit-card")
        }
        if isDebitLike || normalized.contains("银行卡") {
            return AccountVisualMatch(systemSymbol: "account-type-debit-card", colorHex: "4C7DF0", assetName: "account-type-debit-card")
        }
        if normalized.contains("存折") {
            return AccountVisualMatch(systemSymbol: "account-type-passbook", colorHex: "8B4513", assetName: "account-type-passbook")
        }

        // 5. Group-level colored bundled icon fallback (avoids uniform blue).
        switch group {
        case .funds:
            return AccountVisualMatch(systemSymbol: "account-type-other-funds", colorHex: "F6B51F", assetName: "account-type-other-funds")
        case .credit:
            return AccountVisualMatch(systemSymbol: "account-type-other-credit", colorHex: "E34B4B", assetName: "account-type-other-credit")
        case .recharge:
            return AccountVisualMatch(systemSymbol: "account-type-other-recharge", colorHex: "F6B51F", assetName: "account-type-other-recharge")
        case .investment:
            return AccountVisualMatch(systemSymbol: "account-type-other-investment", colorHex: "2E75D4", assetName: "account-type-other-investment")
        case .receivable:
            return AccountVisualMatch(systemSymbol: "account-type-other-receivable", colorHex: "45C69B", assetName: "account-type-other-receivable")
        case .payable:
            return AccountVisualMatch(systemSymbol: "account-type-other-payable", colorHex: "55585E", assetName: "account-type-other-payable")
        }
    }
}
