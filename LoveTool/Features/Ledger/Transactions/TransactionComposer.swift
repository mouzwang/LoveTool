import Observation
import SwiftData
import SwiftUI
import UIKit

struct TransactionKindIconView: View {
    let kind: EntryKind
    var size: CGFloat = 28

    var body: some View {
        Group {
            if kind == .transfer {
                CompactTransferArrows()
                    .stroke(style: StrokeStyle(lineWidth: size * 0.085, lineCap: .round, lineJoin: .round))
                    .frame(width: size, height: size)
            } else {
                Image(systemName: symbolName)
                    .font(.system(size: size))
            }
        }
            .foregroundStyle(tint)
            .accessibilityHidden(true)
    }

    private var symbolName: String {
        switch kind {
        case .income: "arrow.down.circle.fill"
        case .transfer: "arrow.left.arrow.right.circle.fill"
        case .refund: "arrow.uturn.backward.circle.fill"
        case .adjustment: "equal.circle.fill"
        case .expense: "takeoutbag.and.cup.and.straw.fill"
        }
    }

    private var tint: Color {
        switch kind {
        case .income, .refund: AppTheme.income
        case .transfer: AppTheme.transfer
        case .adjustment: AppTheme.secondaryText
        case .expense: AppTheme.expense
        }
    }
}

/// Keeps the arrows inside the original circular icon's footprint, without its fill.
private struct CompactTransferArrows: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * x / 28, y: rect.minY + rect.height * y / 28)
        }
        path.move(to: point(6, 9))
        path.addLine(to: point(22, 9))
        path.move(to: point(18, 5))
        path.addLine(to: point(22, 9))
        path.addLine(to: point(18, 13))
        path.move(to: point(22, 19))
        path.addLine(to: point(6, 19))
        path.move(to: point(10, 15))
        path.addLine(to: point(6, 19))
        path.addLine(to: point(10, 23))
        return path
    }
}

/// Additional metadata must not move the icon below the title/time block.
extension VerticalAlignment {
    private enum TransactionSummaryCenter: AlignmentID {
        static func defaultValue(in context: ViewDimensions) -> CGFloat {
            context[VerticalAlignment.center]
        }
    }
    static let transactionSummaryCenter = VerticalAlignment(TransactionSummaryCenter.self)
}

/// Uses the same category mapping as the composer, including imported subcategories.
struct TransactionCategoryIconView: View {
    let categoryName: String
    let sourceIdentifier: String?
    let ledgerID: UUID?
    let kind: EntryKind
    @Environment(TransactionCatalog.self) private var catalog

    init(entry: LedgerEntry) {
        self.categoryName = entry.categoryName
        self.sourceIdentifier = entry.categorySourceIdentifier
        self.ledgerID = entry.ledger?.id
        self.kind = entry.kind
    }

    init(categoryName: String, sourceIdentifier: String? = nil, ledgerID: UUID?, kind: EntryKind) {
        self.categoryName = categoryName
        self.sourceIdentifier = sourceIdentifier
        self.ledgerID = ledgerID
        self.kind = kind
    }

    private var icon: CategoryIcon {
        catalog.categoryIcon(ledgerID: ledgerID, sourceID: sourceIdentifier, name: categoryName, kind: kind)
    }

    var body: some View {
        Group {
            if kind == .expense || kind == .income {
                let icon = self.icon
                CategoryIconView(assetName: icon.assetName, systemSymbol: icon.systemSymbol)
                    .font(.system(size: 28))
                    .foregroundStyle(kind == .expense ? AppTheme.expenseIcon : AppTheme.incomeIcon)
            } else {
                TransactionKindIconView(kind: kind)
            }
        }
        .frame(width: 28, height: 28)
    }
}

struct TransactionLedgerSnapshot: Identifiable, Hashable {
    let id: UUID
    let name: String
}

struct TransactionAccountSnapshot: Identifiable, Hashable {
    let id: UUID
    let name: String
    let typeName: String
    let systemSymbol: String
    let colorHex: String
    let currencyCode: String
    let balanceMinor: Int64
    let isArchived: Bool
    let isSelectable: Bool
    let ledgerID: UUID?
}

struct TransactionCategorySnapshot: Identifiable, Hashable {
    let id: UUID
    let sourceIdentifier: String?
    let parentSourceIdentifier: String?
    let sourceLevel: Int
    let name: String
    let kind: EntryKind
    let displayAssetName: String?
    let displaySymbol: String
    let sortOrder: Int
    let isArchived: Bool
    let ledgerID: UUID?
}

struct CategoryIcon: Hashable {
    let assetName: String?
    let systemSymbol: String
}

struct CategoryIconView: View {
    let assetName: String?
    let systemSymbol: String

    var body: some View {
        Group {
            if let image = resolvedImage {
                Image(uiImage: image)
                    .resizable()
                    .renderingMode(.template)
                    .scaledToFit()
            } else {
                Image(systemName: systemSymbol)
            }
        }
        .accessibilityLabel("分类图标")
        .accessibilityIdentifier("category-icon-\(assetName ?? systemSymbol)")
    }

    private var resolvedImage: UIImage? {
        guard let assetName else { return nil }

        return CategoryIconImageCache.image(named: assetName)
    }
}

private enum CategoryIconImageCache {
    private static let cache = NSCache<NSString, UIImage>()
    private static let lock = NSLock()
    private static var missingNames: Set<String> = []

    static func image(named assetName: String) -> UIImage? {
        let key = assetName as NSString
        if let cached = cache.object(forKey: key) { return cached }

        lock.lock()
        if missingNames.contains(assetName) {
            lock.unlock()
            return nil
        }
        lock.unlock()

        // CategoryAssets are copied as loose PNG resources rather than an
        // asset catalog. Resolve them from the app bundle explicitly so the
        // same mapping works on device as well as in previews/simulator.
        if let image = UIImage(named: assetName, in: Bundle.main, compatibleWith: nil) {
            cache.setObject(image, forKey: key)
            return image
        }
        let resourcePaths = [
            Bundle.main.path(forResource: assetName, ofType: "png"),
            Bundle.main.path(forResource: assetName, ofType: "png", inDirectory: "CategoryAssets"),
            Bundle.main.resourceURL?.appendingPathComponent("\(assetName).png").path,
            Bundle.main.resourceURL?.appendingPathComponent("CategoryAssets/\(assetName).png").path
        ].compactMap { $0 }

        for path in resourcePaths {
            if let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
               let image = UIImage(data: data, scale: UIScreen.main.scale) {
                cache.setObject(image, forKey: key)
                return image
            }
        }

        // Keep the resolver resilient to Xcode's resource-flattening behavior:
        // enumerate the bundle once when a direct lookup cannot find a file.
        let candidateURLs = (Bundle.main.urls(forResourcesWithExtension: "png", subdirectory: nil) ?? [])
            + (Bundle.main.urls(forResourcesWithExtension: "png", subdirectory: "CategoryAssets") ?? [])
        if let url = candidateURLs.first(where: { $0.deletingPathExtension().lastPathComponent == assetName }) {
            guard let data = try? Data(contentsOf: url) else { return nil }
            let image = UIImage(data: data, scale: UIScreen.main.scale)
            if let image { cache.setObject(image, forKey: key) }
            return image
        }
        lock.lock()
        missingNames.insert(assetName)
        lock.unlock()
        return nil
    }
}

enum CategorySymbolResolver {
    private struct HistoricalIcon {
        let sourceID: String
        let path: CategoryPath
        let asset: String

        init(_ sourceID: String, _ kind: EntryKind, _ parent: String?, _ name: String, _ asset: String) {
            self.sourceID = sourceID
            self.path = CategoryPath(kind: kind, parent: parent, name: name)
            self.asset = asset
        }
    }

    private static let historical: [HistoricalIcon] = [
        .init("0food", .expense, nil, "餐饮", "餐饮"),
        .init("0shop", .expense, nil, "购物", "shop_3"),
        .init("0apparel", .expense, nil, "服饰", "icon_146"),
        .init("0dailyuse", .expense, nil, "日用", "icon_45"),
        .init("0digital", .expense, nil, "数码", "digital_6"),
        .init("0beauty", .expense, nil, "美妆", "icon_46"),
        .init("0skincare", .expense, nil, "护肤", "护肤"),
        .init("0software", .expense, nil, "应用软件", "digital_1"),
        .init("0house", .expense, nil, "住房", "住房"),
        .init("0transportation", .expense, nil, "交通", "icon_83"),
        .init("0entertainment", .expense, nil, "娱乐", "icon_115"),
        .init("0health", .expense, nil, "医疗", "health_7"),
        .init("0communication", .expense, nil, "通讯", "通讯"),
        .init("0car", .expense, nil, "汽车", "icon_80"),
        .init("0study", .expense, nil, "学习", "icon_76"),
        .init("0work", .expense, nil, "办公", "icon_71"),
        .init("0sport", .expense, nil, "运动", "icon_98"),
        .init("0social", .expense, nil, "社交", "社交"),
        .init("0favor", .expense, nil, "人情", "icon_127"),
        .init("0parenting", .expense, nil, "育儿", "icon_124"),
        .init("0pet", .expense, nil, "宠物", "icon_144"),
        .init("0travel", .expense, nil, "旅行", "icon_96"),
        .init("0vacation", .expense, nil, "度假", "度假"),
        .init("0alcohol", .expense, nil, "烟酒", "icon_35"),
        .init("0lottery", .expense, nil, "彩票", "彩票"),
        .init("F6D378C4-0E6C-43F5-A8B3-61CD5931BE42", .expense, nil, "其他", "icon_2"),
        .init("983B7255-331E-4E1D-979F-D51DB0936BC8", .expense, nil, "食品酒水", "food_89"),
        .init("6A527FF6-E9BF-4B1C-BAA9-4D899EE7A714", .expense, nil, "人情费用", "icon_130"),
        .init("8C718688-A156-4518-914D-30DDCC0A35A2", .expense, nil, "金融保险", "health_12"),
        .init("D2CA1D02-0AF0-4170-95D4-F34334CFC9C1", .expense, nil, "筹备婚礼", "icon_19"),
        .init("D7D9D56B-501B-4E7C-8C6F-298B321E5DA6", .expense, nil, "购物消费", "icon_121"),
        .init("F7D88230-51E8-46D3-BAE8-4D9C3D8F51D5", .expense, nil, "出差旅游", "travel_2"),
        .init("78DC8432-BD04-4309-8BB6-28D078E60F2B", .expense, nil, "行车交通", "icon_80"),
        .init("80A6322A-615B-4B79-90A8-0436A449C7CA", .expense, nil, "休闲娱乐", "icon_115"),
        .init("C69BD5FC-53BB-48E9-9709-0F6C9809C631", .expense, nil, "医疗教育", "health_1"),
        .init("07B74B0C-7241-4DAA-B045-F14D3198D52C", .expense, nil, "居家生活", "icon_97"),
        .init("009459AC-5ED9-49B9-8DFD-1EDFAC6BBC40", .expense, nil, "其他杂项", "icon_2"),
        .init("CF001907-FD07-4982-AD49-B6BA3CE967DF", .expense, nil, "交流通讯", "icon_91"),
        .init("FB59E6B3-DCFB-4106-A457-6AB473D6FCCE", .expense, nil, "初始化", "icon_2"),
        .init("0threemeals", .expense, "餐饮", "三餐", "food_17"),
        .init("0book", .expense, "学习", "书籍", "书籍"),
        .init("0bus", .expense, "交通", "公交", "icon_151"),
        .init("0family", .expense, "人情", "家人", "家人"),
        .init("0rent", .expense, "住房", "房租", "finance_3"),
        .init("0clinic", .expense, "医疗", "门诊", "health_9"),
        .init("0hospitalized", .expense, "医疗", "住院", "icon_112"),
        .init("0subway", .expense, "交通", "地铁", "icon_86"),
        .init("0education", .expense, "学习", "教育", "教育"),
        .init("0giftmoney", .expense, "人情", "礼金", "礼金"),
        .init("0fix", .expense, "住房", "维修", "维修"),
        .init("0snack", .expense, "餐饮", "零食", "food_14"),
        .init("0fruit", .expense, "餐饮", "水果", "icon_26"),
        .init("0train", .expense, "交通", "火车", "icon_84"),
        .init("0vaccine", .expense, "医疗", "疫苗", "icon_113"),
        .init("0gift", .expense, "人情", "礼物", "礼物"),
        .init("0utilitybills", .expense, "住房", "水电费", "daily_5"),
        .init("0examination", .expense, "医疗", "体检", "health_3"),
        .init("0donate", .expense, "人情", "捐赠", "捐赠"),
        .init("0vegetable", .expense, "餐饮", "蔬菜", "food_7"),
        .init("0plane", .expense, "交通", "飞机", "travel_4"),
        .init("0insurance", .expense, "医疗", "保险", "health_12"),
        .init("0taxi", .expense, "交通", "打车", "icon_83"),
        .init("458E92A7-D9E4-4DCB-8DE1-AE4A05CD97ED", .expense, "休闲娱乐", "彩票", "icon_120"),
        .init("D4FDA984-A613-4EA5-9BE7-FE7780033DE5", .expense, "居家生活", "水费", "icon_59"),
        .init("4884D5ED-DBC3-4E99-8DA7-19FFC8CE57B4", .expense, "行车交通", "打车", "icon_83"),
        .init("2FDCFB9B-9A19-4967-BD9B-C89166D09964", .expense, "金融保险", "税费", "finance_9"),
        .init("F3A3FB8C-184E-4C5E-955F-B78410148BC2", .expense, "行车交通", "飞机", "icon_82"),
        .init("BF3FFD03-AD9C-4F27-96E6-BFA9521603FF", .expense, "出差旅游", "景点", "icon_94"),
        .init("6E412901-FE62-4619-8880-2237A2E91A74", .expense, "居家生活", "电费", "daily_13"),
        .init("BB7CA02E-99DB-47EC-B574-B88D445CD9D8", .expense, "食品酒水", "晚餐", "food_72"),
        .init("23671A43-5DBB-456C-B9C1-A89C453DDCD2", .expense, "休闲娱乐", "网游", "game_2"),
        .init("415C40B8-DF4B-434D-BCA2-36B0AE9FF574", .expense, "行车交通", "火车", "icon_84"),
        .init("A28CFFAC-32C5-40D2-84C0-DF68D71BDDA3", .expense, "食品酒水", "零食", "food_52"),
        .init("23ACFC24-8645-4696-B089-96EF90898EF9", .expense, "交流通讯", "网费", "work_7"),
        .init("9DB606CB-5E3D-4844-91F0-0B51638C72D0", .expense, "人情费用", "红包", "icon_10"),
        .init("6239A24D-07AF-437B-8012-2D9E732A6CDA", .expense, "休闲娱乐", "棋牌", "game_16"),
        .init("6C6A5FD8-9347-4F21-91C4-A8CB1218A810", .expense, "休闲娱乐", "按摩", "beauty_33"),
        .init("9D5A15A5-7A52-4805-99FE-8AB74CA8EB66", .expense, "人情费用", "寿辰", "icon_22"),
        .init("0FF3BD6B-015F-4187-9007-56A5638C7536", .expense, "行车交通", "公交", "icon_151"),
        .init("DF8368C8-2A95-479A-A60B-83E34CCECD55", .expense, "其他", "积分", "game_6"),
        .init("D22F3262-AD7B-4A97-99CB-5744A6D495E7", .expense, "食品酒水", "早餐", "food_5"),
        .init("8478AA23-AD02-4FAE-812D-3EC0E3E66C7E", .expense, "休闲娱乐", "理发", "beauty_32"),
        .init("BB6484D2-743D-40A5-8668-C8A3F8D5DD09", .expense, "人情费用", "婚嫁", "icon_129"),
        .init("065BA4BB-2BBA-423C-9156-BA76F815E104", .expense, "行车交通", "地铁", "icon_86"),
        .init("90A9D141-0305-4BEA-A5D0-2217F3CD17B5", .expense, "休闲娱乐", "运动", "icon_99"),
        .init("6AA39EAA-0241-4499-88ED-F206D827E2E9", .expense, "食品酒水", "午餐", "food_30"),
        .init("9DAA0CD9-A896-4523-AF54-623A2B03273F", .expense, "行车交通", "租车", "car_1"),
        .init("BAABEB9D-D748-4570-B69F-71BFAA90C0BA", .expense, "行车交通", "单车", "icon_155"),
        .init("182A3192-3074-4E4B-A353-5B8386EBF2D8", .expense, "食品酒水", "买菜", "food_46"),
        .init("408CB714-FB5F-4005-A266-B70D58D74843", .expense, "居家生活", "房租", "daily_19"),
        .init("9872A8B9-F6EB-47A4-9D0B-0465ED8202EA", .expense, "食品酒水", "水果", "food_41"),
        .init("13D4991F-861C-4DE6-BAF6-8526CF55295A", .expense, "休闲娱乐", "电影", "game_5"),
        .init("95275649-BF7D-4CAF-99BE-A07D9AF40A11", .expense, "人情费用", "请客", "icon_36"),
        .init("60B456C3-76D1-4385-975D-209C4149BF03", .expense, "出差旅游", "交通费", "icon_85"),
        .init("5C5E93FD-26B3-4ECB-A2C9-526415817575", .expense, "其他", "零花钱", "icon_3"),
        .init("2B0172A0-364F-49B0-98D7-787AF1F136A8", .expense, "筹备婚礼", "火车票", "icon_84"),
        .init("BB77B9B2-FDA0-4F6F-8623-A43A5484D1C2", .expense, "医疗教育", "药品费", "health_15"),
        .init("5F33EE70-C1DF-4280-90C9-D64EC6F75EB2", .expense, "出差旅游", "餐饮费", "food_54"),
        .init("6F95326B-89C7-495D-9C8B-BE56F3F61430", .expense, "医疗教育", "治疗费", "health_9"),
        .init("FED304C7-CF26-4C46-AE8F-FC454E63A01A", .expense, "人情费用", "伴手礼", "icon_131"),
        .init("863F584A-3FDB-4F17-AA85-E88222059A3B", .expense, "居家生活", "燃气费", "daily_20"),
        .init("1D5C24B4-54D6-45E1-9E1C-3C09DAFF14CC", .expense, "出差旅游", "住宿费", "icon_95"),
        .init("BF4CC6CE-1F5D-4772-865A-6B90746DABA0", .expense, "居家生活", "快递费", "daily_14"),
        .init("67B5675B-50AE-4BCA-843D-B1963EFE6309", .expense, "食品酒水", "伙食费", "food_23"),
        .init("9A18B55B-16CF-4047-8137-CD9FDC9B241F", .expense, "筹备婚礼", "婚纱照", "icon_72"),
        .init("46A9B0B4-414A-4593-AD88-AF41E55018B1", .expense, "筹备婚礼", "婚鞋佩饰", "icon_55"),
        .init("C6FB4BAD-5279-4DD2-B5BE-E5EEC47CE1E4", .expense, "购物消费", "厨房用品", "food_66"),
        .init("5531F15B-6B54-4331-9BE0-9188FD656AD7", .expense, "购物消费", "家具家电", "icon_64"),
        .init("E9C97567-2CAF-4450-BACF-DCA3144D5A70", .expense, "购物消费", "家居饰品", "daily_79"),
        .init("91BAC80D-6D71-4379-97F6-8E1587A3D640", .expense, "金融保险", "人身保险", "health_12"),
        .init("88293DAC-2230-4CEB-BA2F-1B429176E8E6", .expense, "筹备婚礼", "四大金刚", "icon_130"),
        .init("19BFC9F7-E3F1-418B-9AC3-369B30E8993A", .expense, "金融保险", "银行手续", "finance_2"),
        .init("F48C22FE-0B38-46D6-9B1A-457E13C78499", .expense, "金融保险", "投资亏损", "finance_7"),
        .init("0044F1F8-5716-4C25-AA77-D36B65E1EA5E", .expense, "金融保险", "赔偿罚款", "finance_13"),
        .init("8E8DA5A6-CFE7-4632-A315-C1E77926C50E", .expense, "购物消费", "会员充值", "game_8"),
        .init("49DE99A7-063C-4A73-8783-77D9C83B2D58", .expense, "购物消费", "美发美甲", "beauty_2"),
        .init("D708E3F2-5763-41D3-AAA1-DE7EAFDBA554", .expense, "购物消费", "美妆护肤", "beauty_17"),
        .init("81B179CA-71E7-4037-9B14-12AD2C7BBDD7", .expense, "食品酒水", "外出美食", "food_11"),
        .init("10DBF994-D4C5-44A1-A497-43A1CC7944AE", .expense, "购物消费", "日常用品", "daily_35"),
        .init("5769E51F-5109-46B7-947A-369DAEC4DFD1", .expense, "出差旅游", "出行用品", "travel_2"),
        .init("300BFDEF-8A17-4DD1-8F4B-C16FCF9B84AF", .expense, "筹备婚礼", "西服婚纱", "icon_54"),
        .init("6999E211-7165-43FD-B6F2-13E9446EEFCB", .expense, "购物消费", "衣裤鞋帽", "icon_146"),
        .init("D2D8B5A0-C351-4AC7-8B0E-5828DB29EBE2", .expense, "购物消费", "超市购物", "shop_3"),
        .init("141E97A8-BF50-413B-B027-18ACA71CA848", .expense, "购物消费", "珠宝首饰", "icon_40"),
        .init("9D2657E7-C247-4E1D-973C-5B64C0997C6F", .expense, "其他杂项", "烂账损失", "finance_7"),
        .init("BB0AEBBE-493F-453E-8731-A7567232E857", .expense, "筹备婚礼", "入住酒店", "icon_95"),
        .init("2CE8E954-41BC-4C8F-A090-F803A3333A5E", .expense, "食品酒水", "柴米油盐", "food_20"),
        .init("503A5ADC-CE14-4F16-9F07-ABC3190D49A9", .expense, "购物消费", "书报杂志", "icon_76"),
        .init("2995393E-1A53-45B0-A985-BE65E6FC4427", .expense, "休闲娱乐", "其他娱乐", "icon_115"),
        .init("B642942B-0F10-447A-B275-66145FB755D2", .expense, "其他杂项", "其他支出", "icon_2"),
        .init("4689A9BB-EF1D-46EF-B845-56746F015632", .expense, "购物消费", "清洁用品", "daily_32"),
        .init("5A9F9FF1-5AEB-40DE-BAA4-942151762E4C", .expense, "购物消费", "洗护用品", "daily_23"),
        .init("06F1D902-52B2-46E8-A4A5-4A166E1B566A", .expense, "金融保险", "房屋首付", "finance_3"),
        .init("32D5DB46-FBC3-4A33-967C-420475A08F3E", .expense, "筹备婚礼", "婚戒五金", "icon_41"),
        .init("52B74B2A-FF3E-4564-AAE3-48A35CA9C547", .expense, "食品酒水", "甜品饮水", "food_15"),
        .init("7BF7A911-484A-4017-A0F2-D26BA42FB1D2", .expense, "购物消费", "运动器械", "icon_154"),
        .init("5B5E7749-887C-4792-9391-41AEE2352FD9", .expense, "人情费用", "孝敬长辈", "icon_126"),
        .init("71A3669F-926D-487E-A70F-8850549FD690", .expense, "交流通讯", "手机话费", "icon_91"),
        .init("03F11803-83D5-4A96-AE68-0EB51C9741B8", .expense, "筹备婚礼", "婚礼物料", "icon_134"),
        .init("8B9742AB-8FB2-4723-A223-F89004A629C2", .expense, "购物消费", "办公用品", "work_15"),
        .init("BF455F62-194D-428E-91A7-A2EB649F2489", .expense, "购物消费", "电子数码", "digital_6"),
        .init("1salary", .income, nil, "工资", "工资"),
        .init("1bonus", .income, nil, "奖金", "奖金"),
        .init("1workovertime", .income, nil, "加班", "digital_12"),
        .init("1welfare", .income, nil, "福利", "福利"),
        .init("1providentund", .income, nil, "公积金", "finance_3"),
        .init("1redenvelope", .income, nil, "红包", "红包"),
        .init("1parttime", .income, nil, "兼职", "兼职"),
        .init("1sideline", .income, nil, "副业", "work_12"),
        .init("1refund", .income, nil, "退税", "退款"),
        .init("1invest", .income, nil, "投资", "投资"),
        .init("1unexpectedincome", .income, nil, "意外收入", "icon_12"),
        .init("1other", .income, nil, "其他", "icon_2"),
        .init("974AB52B-E7C3-473B-BE05-DCDD41711F19", .income, nil, "食品酒水", "food_89"),
        .init("7BE4987D-9481-4E0B-8785-5DFBA20139AE", .income, nil, "人情收礼", "icon_131"),
        .init("5DD8F6EC-630E-4906-89AC-0E6A6039C0BD", .income, nil, "人情费用", "icon_130"),
        .init("094F98E3-CBE7-47E0-A568-E95E5E8D66C9", .income, nil, "职业收入", "icon_78"),
        .init("8FFA4D53-0F4B-4FB9-B198-D600803DA58E", .income, nil, "筹备婚礼", "icon_19"),
        .init("081F6D5E-94CC-4247-ADEC-8665B8FAF404", .income, nil, "购物消费", "icon_121"),
        .init("46387F12-C556-4F8A-8F10-99C6C54CB0C2", .income, nil, "出差旅游", "travel_2"),
        .init("63DE9869-F0C7-4446-90F9-ACCCDFB28EB3", .income, nil, "行车交通", "icon_80"),
        .init("7BE48EE5-98E1-4C4F-B426-C8423F11B7B9", .income, nil, "休闲娱乐", "icon_115"),
        .init("5AB2461B-23F0-4530-90A6-D441258393B8", .income, nil, "医疗教育", "health_1"),
        .init("04C1FCF0-0C02-4C93-B96A-FA3AD624DDC6", .income, nil, "居家生活", "icon_97"),
        .init("8B0260A9-BF88-4BD2-86D1-3B44008C10BC", .income, nil, "其他收入", "icon_6"),
        .init("B208F9E0-0B98-434E-8E53-F323CB727592", .income, nil, "其他杂项", "icon_2"),
        .init("64E81F24-7F77-4ABA-BA7D-3E3F4274ECFE", .income, nil, "初始化", "icon_2"),
        .init("ACC3E953-8A75-40FF-BE20-D7936ADD97E1", .income, "行车交通", "飞机", "icon_82"),
        .init("6AE839B4-001B-425D-9B1C-53452D77DDA7", .income, "出差旅游", "景点", "icon_94"),
        .init("2F7D0435-D577-4FFB-BC99-B25A142271EA", .income, "食品酒水", "晚餐", "food_72"),
        .init("8649EF32-382A-48BC-AC59-59E89D1783AA", .income, "其他收入", "冲账", "finance_10"),
        .init("F1FB3980-1FF0-4CFA-9518-31A9450E7B98", .income, "行车交通", "火车", "icon_84"),
        .init("9BAB5AE8-E7D9-4ACF-A3F2-0E2D3B9B58C0", .income, "人情费用", "红包", "icon_10"),
        .init("4DA64DD1-3BBF-4A06-8E57-10CD6AFB2A3C", .income, "休闲娱乐", "按摩", "beauty_33"),
        .init("FEE63AA4-BACA-4D63-8707-AE4C799E4847", .income, "行车交通", "公交", "icon_151"),
        .init("65538C3D-CE2E-44DC-8214-D7FB2A995D15", .income, "其他", "积分", "game_6"),
        .init("301EC0AC-7ECC-48D7-A680-39AA63584D95", .income, "休闲娱乐", "理发", "beauty_32"),
        .init("EA48DB04-F582-4F98-A21E-DBD70C6FE890", .income, "休闲娱乐", "运动", "icon_99"),
        .init("1D71A06B-0EC4-4748-AB13-D644B4AFC3A3", .income, "行车交通", "单车", "icon_155"),
        .init("8D785063-65B0-4D60-81D6-1635EC2BC832", .income, "食品酒水", "买菜", "food_46"),
        .init("4902C89E-44C1-49EF-954C-993D31538E3F", .income, "居家生活", "房租", "daily_19"),
        .init("2BE33F58-0504-462A-AFCB-C293ADEB23D9", .income, "休闲娱乐", "电影", "game_5"),
        .init("0F86F008-47CE-4623-ACFD-AAF54F600578", .income, "出差旅游", "交通费", "icon_85"),
        .init("62430F2A-2869-4DF2-9958-2F864128170B", .income, "筹备婚礼", "火车票", "icon_84"),
        .init("9832B1AD-EE38-45C0-A746-EF8C6C439F4F", .income, "医疗教育", "药品费", "health_15"),
        .init("5BE5EDE6-E1A2-4D16-B259-B6D8BA449C9F", .income, "人情费用", "伴手礼", "icon_131"),
        .init("DF7387C4-9B17-479B-AEE7-A8CD8EE56836", .income, "出差旅游", "住宿费", "icon_95"),
        .init("99BCE4E7-8C01-453D-9AF7-727D503C5FA5", .income, "居家生活", "快递费", "daily_14"),
        .init("63799C93-0AC6-4697-B049-3BB1EE65E4E0", .income, "食品酒水", "伙食费", "food_23"),
        .init("A61F9409-10BB-4B9C-BC2F-182BA509714F", .income, "筹备婚礼", "婚纱照", "icon_72"),
        .init("6D5757F5-0922-4BE3-A214-A3D7ADDF3560", .income, "购物消费", "厨房用品", "food_66"),
        .init("18092D24-02CF-43D3-B937-50C5FE1321C3", .income, "购物消费", "家具家电", "icon_64"),
        .init("290EAE98-0A3D-459B-A015-A14323CDDDE9", .income, "其他收入", "闲置回收", "finance_19"),
        .init("A9698E38-C3F8-4CEA-AEC8-27F328B203A1", .income, "购物消费", "美发美甲", "beauty_2"),
        .init("5F402C8F-EF98-4278-BFCC-805538D2BDB2", .income, "其他收入", "保险理赔", "finance_16"),
        .init("74F847EC-A122-47C9-B24D-A28484207B65", .income, "购物消费", "美妆护肤", "beauty_17"),
        .init("41BF0462-5332-482F-88B3-3FE96AFE2507", .income, "人情收礼", "节日红包", "icon_138"),
        .init("8035E844-3509-47A0-B445-AEC58475D12B", .income, "其他收入", "中奖收入", "icon_7"),
        .init("375ED018-A605-4106-A99B-B764A99E6F19", .income, "食品酒水", "外出美食", "food_11"),
        .init("D1A26936-1327-475D-BE0C-1E5718E1AF59", .income, "购物消费", "日常用品", "daily_35"),
        .init("16950767-B60D-46B6-BD8C-DAA5288586A3", .income, "职业收入", "利息收入", "finance_12"),
        .init("3BAE8FB3-3714-45E1-B6CC-E155AC528767", .income, "筹备婚礼", "西服婚纱", "icon_54"),
        .init("64699BE0-A568-4485-9DE6-186111866363", .income, "购物消费", "衣裤鞋帽", "icon_146"),
        .init("F78D4458-EFE3-4CFF-96CE-483E61988DE7", .income, "其他收入", "意外来钱", "icon_5"),
        .init("E2D1FAE7-A111-489C-AAA6-FDEC35FC802C", .income, "购物消费", "超市购物", "shop_3"),
        .init("11194C60-49C3-406C-9AAF-B8B8CE49EAFF", .income, "职业收入", "工资收入", "icon_14"),
        .init("CA689BFF-8562-4522-8192-D265ABCE17B4", .income, "筹备婚礼", "入住酒店", "icon_95"),
        .init("5407B1E6-9BE1-4872-BBEF-88304C79DD9A", .income, "其他收入", "租房补贴", "daily_19"),
        .init("AE108606-B770-43E1-B878-AC1BD8BD5958", .income, "其他杂项", "其他支出", "icon_2"),
        .init("12FAA847-980C-4E2D-8B26-7EACFD62F0FF", .income, "人情收礼", "婚嫁收礼", "icon_18"),
        .init("0152D46C-B880-464E-BBDE-BE5E6B8130A0", .income, "其他收入", "经营所得", "shop_2"),
        .init("C6CD7102-BBA9-4E55-86C1-1D6D579524BE", .income, "其他收入", "A钱", "finance_2"),
        .init("91FBDDDF-67F9-4EAA-A0DF-43493DAD6135", .income, "食品酒水", "甜品饮水", "food_15"),
        .init("3C5E60D3-BBCD-4018-8ACE-465287D451D2", .income, "人情费用", "孝敬长辈", "icon_126"),
        .init("FA9BDCDD-064D-4600-BCEA-CD25082B66EB", .income, "筹备婚礼", "婚礼物料", "icon_134"),
        .init("80B83919-5D3D-4716-9589-BE36DF96C67B", .income, "职业收入", "理财收入", "finance_1"),
        .init("DAE0C9B2-E9B7-4A9E-95F9-77974C8485C3", .income, "购物消费", "电子数码", "digital_6"),
        .init("EE7EF1FA-FE79-4817-B15F-7DAEB1353CC0", .income, "职业收入", "兼职收入", "icon_78"),
        .init("4ECD0B76-8F88-477A-A994-6D90521CC437", .income, "职业收入", "奖金收入", "icon_13"),
    ]

    private static let sourceAssetNames = Dictionary(uniqueKeysWithValues: historical.map { ($0.sourceID, $0.asset) })
    private static let historicalPaths = Dictionary(uniqueKeysWithValues: historical.map { ($0.path, $0.asset) })
    private static let historicalDirections = Dictionary(grouping: historical, by: \.path.name)
    private static let standardPaths = Dictionary(uniqueKeysWithValues: LedgerCategorySeeder.groups.flatMap { group in
        [(CategoryPath(kind: group.kind, parent: nil, name: group.name), group.asset)] +
            group.children.map { (CategoryPath(kind: group.kind, parent: group.name, name: $0.name), $0.asset) }
    })
    private static let standardNames = Dictionary(grouping: standardPaths, by: { item in
        CategoryPath(kind: item.key.kind, parent: nil, name: item.key.name)
    }).compactMapValues { items -> String? in
        let assets = Set(items.map(\.value))
        return assets.count == 1 ? assets.first : nil
    }
    private static let importAliases: [String: String] = [
        "手机费": "手机话费", "移动话费": "手机话费", "手机费用": "手机话费",
        "上网费": "网费", "網費": "网费", "公车": "公交", "公共交通": "公交", "巴士": "公交",
        "捷运": "地铁", "捷運": "地铁", "油费": "加油", "加油费": "加油", "加油站": "加油",
        "停车费": "停车", "车辆保养": "保养", "驾驶证": "驾照",
        "K 歌": "K歌", "KTV": "K歌", "A 款": "A款", "坏账损失": "烂账损失", "加班费": "加班收入"
    ]
    static let assetNamesForSearch: [String: [String]] = {
        var names: [String: [String]] = [:]
        for (name, key) in nameAssetNames.sorted(by: { $0.key < $1.key }) { names[key, default: []].append(name) }
        for entry in historical where !(names[entry.asset] ?? []).contains(entry.path.name) {
            names[entry.asset, default: []].append(entry.path.name)
        }
        return names
    }()

    private static let nameAssetNames: [String: String] = [
        "A钱": "finance_2",
        "三餐": "food_17",
        "中奖收入": "icon_7",
        "书报杂志": "icon_76",
        "书籍": "书籍",
        "买菜": "food_46",
        "交流通讯": "icon_91",
        "交通": "icon_83",
        "交通费": "icon_85",
        "人情": "icon_127",
        "人情收礼": "icon_131",
        "人情费用": "icon_130",
        "人身保险": "health_12",
        "休闲娱乐": "icon_115",
        "伙食费": "food_23",
        "会员充值": "game_8",
        "伴手礼": "icon_131",
        "住宿费": "icon_95",
        "住房": "住房",
        "住院": "icon_112",
        "体检": "health_3",
        "保险": "health_12",
        "保险理赔": "finance_16",
        "入住酒店": "icon_95",
        "公交": "icon_151",
        "公积金": "finance_3",
        "其他": "icon_2",
        "其他娱乐": "icon_115",
        "其他支出": "icon_2",
        "其他收入": "icon_6",
        "其他杂项": "icon_2",
        "兼职": "兼职",
        "兼职收入": "icon_78",
        "冲账": "finance_10",
        "出差旅游": "travel_2",
        "出行用品": "travel_2",
        "初始化": "icon_2",
        "利息收入": "finance_12",
        "副业": "work_12",
        "办公": "icon_71",
        "办公用品": "work_15",
        "加班": "digital_12",
        "医疗": "health_7",
        "医疗教育": "health_1",
        "午餐": "food_30",
        "单车": "icon_155",
        "厨房用品": "food_66",
        "四大金刚": "icon_130",
        "地铁": "icon_86",
        "外出美食": "food_11",
        "奖金": "奖金",
        "奖金收入": "icon_13",
        "娱乐": "icon_115",
        "婚嫁": "icon_129",
        "婚嫁收礼": "icon_18",
        "婚戒五金": "icon_41",
        "婚礼物料": "icon_134",
        "婚纱照": "icon_72",
        "婚鞋佩饰": "icon_55",
        "孝敬长辈": "icon_126",
        "学习": "icon_76",
        "宠物": "icon_144",
        "家人": "家人",
        "家具家电": "icon_64",
        "家居饰品": "daily_79",
        "寿辰": "icon_22",
        "居家生活": "icon_97",
        "工资": "工资",
        "工资收入": "icon_14",
        "应用软件": "digital_1",
        "度假": "度假",
        "彩票": "彩票",
        "快递费": "daily_14",
        "意外收入": "icon_12",
        "意外来钱": "icon_5",
        "房屋首付": "finance_3",
        "房租": "finance_3",
        "手机话费": "icon_91",
        "打车": "icon_83",
        "投资": "投资",
        "投资亏损": "finance_7",
        "护肤": "护肤",
        "按摩": "beauty_33",
        "捐赠": "捐赠",
        "教育": "教育",
        "数码": "digital_6",
        "旅行": "icon_96",
        "日常用品": "daily_35",
        "日用": "icon_45",
        "早餐": "food_5",
        "晚餐": "food_72",
        "景点": "icon_94",
        "服饰": "icon_146",
        "柴米油盐": "food_20",
        "棋牌": "game_16",
        "水果": "icon_26",
        "水电费": "daily_5",
        "水费": "icon_59",
        "汽车": "icon_80",
        "治疗费": "health_9",
        "洗护用品": "daily_23",
        "清洁用品": "daily_32",
        "火车": "icon_84",
        "火车票": "icon_84",
        "烂账损失": "finance_7",
        "烟酒": "icon_35",
        "燃气费": "daily_20",
        "珠宝首饰": "icon_40",
        "理发": "beauty_32",
        "理财收入": "finance_1",
        "甜品饮水": "food_15",
        "电子数码": "digital_6",
        "电影": "game_5",
        "电费": "daily_13",
        "疫苗": "icon_113",
        "礼物": "礼物",
        "礼金": "礼金",
        "社交": "社交",
        "福利": "福利",
        "租房补贴": "daily_19",
        "租车": "car_1",
        "积分": "game_6",
        "税费": "finance_9",
        "筹备婚礼": "icon_19",
        "红包": "红包",
        "经营所得": "shop_2",
        "维修": "维修",
        "网游": "game_2",
        "网费": "work_7",
        "美发美甲": "beauty_2",
        "美妆": "icon_46",
        "美妆护肤": "beauty_17",
        "职业收入": "icon_78",
        "育儿": "icon_124",
        "节日红包": "icon_138",
        "药品费": "health_15",
        "蔬菜": "food_7",
        "行车交通": "icon_80",
        "衣裤鞋帽": "icon_146",
        "西服婚纱": "icon_54",
        "请客": "icon_36",
        "购物": "shop_3",
        "购物消费": "icon_121",
        "赔偿罚款": "finance_13",
        "超市购物": "shop_3",
        "运动": "icon_98",
        "运动器械": "icon_154",
        "退税": "退款",
        "通讯": "通讯",
        "金融保险": "health_12",
        "银行手续": "finance_2",
        "门诊": "health_9",
        "闲置回收": "finance_19",
        "零花钱": "icon_3",
        "零食": "food_14",
        "飞机": "travel_4",
        "食品酒水": "food_89",
        "餐饮": "餐饮",
        "餐饮费": "food_54",
    ]

    static func icon(for name: String, parentName: String?, sourceIdentifier: String?, storedSymbol: String, kind: EntryKind) -> CategoryIcon {
        let fallback = defaultSymbol(for: kind)
        if storedSymbol.hasPrefix("asset:") {
            let key = String(storedSymbol.dropFirst(6))
            return CategoryIcon(assetName: CategoryIconCatalog.keys.contains(key) ? key : nil, systemSymbol: fallback)
        }
        if storedSymbol.hasPrefix("sf:") {
            let symbol = String(storedSymbol.dropFirst(3))
            return CategoryIcon(assetName: nil, systemSymbol: UIImage(systemName: symbol) == nil ? fallback : symbol)
        }
        let name = clean(name)
        let path = CategoryPath(kind: kind, parent: parentName.map(clean), name: name)
        let asset = sourceIdentifier.flatMap { sourceAssetNames[$0] }
            ?? (parentName == nil ? nil : standardPaths[path])
            ?? nameAssetNames[name]
            ?? standardPaths[path] ?? standardNames[path]
        let symbol = knownSymbols[name] ?? storedSymbol
        return CategoryIcon(assetName: asset, systemSymbol: asset != nil || UIImage(systemName: symbol) == nil ? fallback : symbol)
    }

    static func defaultSymbol(for kind: EntryKind) -> String {
        kind == .income ? "arrow.down.circle" : "receipt"
    }

    static func importFallback(for kind: EntryKind) -> String {
        kind == .income ? "import_income_default_icon" : "import_outcome_default_icon"
    }

    static func importAsset(for path: CategoryPath) -> String {
        let normalized = CategoryPath(kind: path.kind, parent: path.parent.map(clean), name: clean(path.name))
        guard normalized.kind == .expense || normalized.kind == .income else { return importFallback(for: normalized.kind) }
        if let asset = standardPaths[normalized] { return asset }
        if let asset = specificAsset(for: normalized) { return CategoryIconCatalog.canonicalKey(for: asset) }
        if let parent = normalized.parent,
           !["其他", "其他支出", "其他收入", "其他杂项"].contains(parent),
           let asset = specificAsset(for: CategoryPath(kind: normalized.kind, parent: nil, name: parent)) {
            return CategoryIconCatalog.canonicalKey(for: asset)
        }
        return importFallback(for: normalized.kind)
    }

    private static func specificAsset(for path: CategoryPath) -> String? {
        if let asset = standardPaths[path] ?? historicalPaths[path] { return asset }
        if path.kind == .expense && ["三餐", "早午晚餐", "一日三餐"].contains(path.name) {
            return "food_54"
        }
        let namePath = CategoryPath(kind: path.kind, parent: nil, name: path.name)
        if let asset = standardNames[namePath] { return asset }
        if historicalDirections[path.name]?.contains(where: { $0.path.kind == path.kind }) == true {
            return nameAssetNames[path.name]
        }
        guard let name = importAliases[path.name] else { return nil }
        return standardPaths[CategoryPath(kind: path.kind, parent: path.parent, name: name)]
            ?? historicalPaths[CategoryPath(kind: path.kind, parent: path.parent, name: name)]
            ?? standardNames[CategoryPath(kind: path.kind, parent: nil, name: name)]
    }

    private static let knownSymbols: [String: String] = [
        "餐饮": "takeoutbag.and.cup.and.straw", "购物": "cart", "服饰": "tshirt",
        "日用": "basket", "数码": "iphone", "美妆": "comb",
        "护肤": "water.waves", "应用软件": "app.badge", "住房": "house",
        "交通": "car", "汽车": "car.side", "娱乐": "gamecontroller", "医疗": "cross.case",
        "通讯": "phone", "学习": "books.vertical", "办公": "printer",
        "运动": "figure.run", "社交": "person.2", "人情": "person.2.fill",
        "育儿": "figure.and.child.holdinghands", "宠物": "pawprint", "旅行": "suitcase.rolling",
        "度假": "beach.umbrella", "烟酒": "wineglass", "彩票": "ticket",
        "食品酒水": "fork.knife", "视频酒水": "fork.knife", "人情费用": "person.2.fill", "金融保险": "shield.lefthalf.filled",
        "行车交通": "car.side", "休闲娱乐": "gamecontroller", "购物消费": "cart",
        "居家生活": "house", "医疗教育": "cross.case", "交流通讯": "phone",
        "出差旅游": "airplane", "筹备婚礼": "heart.fill", "其他杂项": "ellipsis.circle",
        "其他": "ellipsis.circle", "工资": "banknote", "奖金": "gift", "加班": "clock.badge.checkmark",
        "福利": "giftcard", "公积金": "house.and.flag", "红包": "envelope.fill",
        "兼职": "briefcase", "副业": "laptopcomputer", "退税": "arrow.uturn.backward.circle",
        "投资": "chart.line.uptrend.xyaxis", "意外收入": "sparkles", "其他收入": "plus.circle",
        "职业收入": "briefcase.fill", "人情收礼": "gift.fill"
    ]

    static func compatibleNames(for name: String) -> [String] {
        let normalized = importAliases[name] ?? name
        let equivalent = [
            ["食品酒水", "餐饮"], ["行车交通", "交通"], ["休闲娱乐", "娱乐"],
            ["医疗教育", "医疗保健", "医疗"], ["居家生活", "居家物业", "住房", "日用"],
            ["购物消费", "购物"],
            ["衣服饰品", "服饰"], ["手机费", "手机话费"], ["上网费", "网费"],
            ["数码", "电子数码"], ["工资", "工资收入"], ["奖金", "奖金收入"],
            ["兼职", "兼职收入"], ["投资", "理财收入"], ["公车", "公交", "公共交通"]
        ].first { $0.contains(normalized) } ?? []
        let broader: [String: [String]] = [
            "早餐": ["三餐", "早午晚餐", "食品酒水", "餐饮"],
            "午餐": ["三餐", "早午晚餐", "食品酒水", "餐饮"],
            "晚餐": ["三餐", "早午晚餐", "食品酒水", "餐饮"],
            "三餐": ["食品酒水", "餐饮"], "购物": ["日常用品", "居家生活", "居家物业"],
            "购物消费": ["日常用品", "居家生活", "居家物业"],
            "加油": ["行车交通", "交通"], "停车": ["行车交通", "交通"],
            "话剧": ["休闲娱乐", "娱乐"], "K歌": ["休闲娱乐", "娱乐"], "温泉洗浴": ["休闲娱乐", "娱乐"]
        ]
        let exact = normalized == name ? [name] : [name, normalized]
        return exact + equivalent.filter { !exact.contains($0) } + (broader[normalized] ?? [])
    }

    static func clean(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct CategoryPath: Hashable {
    let kind: EntryKind
    let parent: String?
    let name: String
}

struct CategoryIconIndex {
    struct Source: Hashable {
        let ledgerID: UUID?
        let sourceID: String
    }

    private struct Name: Hashable {
        let ledgerID: UUID?
        let kind: EntryKind
        let name: String
    }

    private var bySource: [Source: CategoryIcon] = [:]
    private var byName: [Name: [CategoryIcon]] = [:]

    mutating func add(_ category: LedgerCategory, icon: CategoryIcon) {
        let ledgerID = category.ledger?.id
        if let sourceID = category.sourceIdentifier {
            bySource[Source(ledgerID: ledgerID, sourceID: sourceID)] = icon
        }
        byName[Name(ledgerID: ledgerID, kind: category.kind, name: category.name), default: []].append(icon)
    }

    func icon(ledgerID: UUID?, sourceID: String?, name: String, kind: EntryKind) -> CategoryIcon {
        if let sourceID, let icon = bySource[Source(ledgerID: ledgerID, sourceID: sourceID)] { return icon }
        if sourceID == nil, let icons = byName[Name(ledgerID: ledgerID, kind: kind, name: name)], icons.count == 1,
           let icon = icons.first { return icon }
        return CategorySymbolResolver.icon(for: name, parentName: nil, sourceIdentifier: sourceID, storedSymbol: "", kind: kind)
    }
}

@Observable
@MainActor
final class TransactionCatalog {
    private(set) var ledgers: [TransactionLedgerSnapshot] = []
    private(set) var accounts: [TransactionAccountSnapshot] = []
    private(set) var isReady = false

    private var rootCategories: [String: [TransactionCategorySnapshot]] = [:]
    private var childCategories: [CategoryIconIndex.Source: [TransactionCategorySnapshot]] = [:]
    private var iconIndex = CategoryIconIndex()
    private var displaySymbols: [String] = []

    func refresh(from context: ModelContext) {
        let trace = PerformanceTrace.begin("CatalogRefresh")
        defer { trace.end() }
        let ledgerModels = (try? context.fetch(FetchDescriptor<Ledger>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        let accountModels = (try? context.fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        let categoryModels = (try? context.fetch(FetchDescriptor<LedgerCategory>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []

        ledgers = ledgerModels.map { TransactionLedgerSnapshot(id: $0.id, name: $0.name) }
        accounts = accountModels.map { account in
            TransactionAccountSnapshot(
                id: account.id,
                name: account.name,
                typeName: account.typeName,
                systemSymbol: account.systemSymbol,
                colorHex: account.colorHex,
                currencyCode: account.currencyCode,
                balanceMinor: account.currentBalanceMinor ?? account.openingBalanceMinor,
                isArchived: account.isArchived,
                isSelectable: account.isSelectable,
                ledgerID: account.ledger?.id
            )
        }

        var index = CategoryIconIndex()
        let snapshots = categoryModels.map { category in
            let icon = CategorySymbolResolver.icon(
                for: category.name,
                parentName: nil,
                sourceIdentifier: category.sourceIdentifier,
                storedSymbol: category.systemSymbol,
                kind: category.kind
            )
            index.add(category, icon: icon)
            return TransactionCategorySnapshot(
                id: category.id,
                sourceIdentifier: category.sourceIdentifier,
                parentSourceIdentifier: category.parentSourceIdentifier,
                sourceLevel: category.sourceLevel,
                name: category.name,
                kind: category.kind,
                displayAssetName: icon.assetName,
                displaySymbol: icon.systemSymbol,
                sortOrder: category.sortOrder,
                isArchived: category.isArchived,
                ledgerID: category.ledger?.id
            )
        }
        iconIndex = index
        rebuildIndexes(from: snapshots)
        displaySymbols = Array(Set(snapshots.map(\.displaySymbol)))
        isReady = true
    }

    func refreshAccountBalances(affectedIDs: Set<UUID>, in context: ModelContext) {
        guard !affectedIDs.isEmpty else { return }
        let ids = Array(affectedIDs)
        let descriptor = FetchDescriptor<Account>(predicate: #Predicate { ids.contains($0.id) })
        guard let updated = try? context.fetch(descriptor) else { return }
        let balances = Dictionary(uniqueKeysWithValues: updated.map {
            ($0.id, $0.currentBalanceMinor ?? $0.openingBalanceMinor)
        })
        var next = accounts
        var changed = false
        for (index, account) in accounts.enumerated() {
            guard let balance = balances[account.id], balance != account.balanceMinor else { continue }
            next[index] = TransactionAccountSnapshot(
                id: account.id, name: account.name, typeName: account.typeName, systemSymbol: account.systemSymbol,
                colorHex: account.colorHex, currencyCode: account.currencyCode, balanceMinor: balance,
                isArchived: account.isArchived, isSelectable: account.isSelectable, ledgerID: account.ledgerID
            )
            changed = true
        }
        if changed { accounts = next }
    }

    func prewarmSymbols() {
        let symbols = displaySymbols
        Task { @MainActor in
            for symbol in symbols {
                _ = UIImage(systemName: symbol)
                await Task.yield()
            }
        }
    }

    func selectableAccounts(including ids: [UUID?]) -> [TransactionAccountSnapshot] {
        let retained = Set(ids.compactMap { $0 })
        return accounts.filter { account in
            (!account.isArchived && account.isSelectable) || retained.contains(account.id)
        }
    }

    func roots(kind: EntryKind, ledgerID: UUID?) -> [TransactionCategorySnapshot] {
        rootCategories[rootKey(kind: kind, ledgerID: ledgerID)] ?? []
    }

    func children(of category: TransactionCategorySnapshot) -> [TransactionCategorySnapshot] {
        guard let sourceIdentifier = category.sourceIdentifier else { return [] }
        return childCategories[.init(ledgerID: category.ledgerID, sourceID: sourceIdentifier)] ?? []
    }

    func categoryIcon(ledgerID: UUID?, sourceID: String?, name: String, kind: EntryKind) -> CategoryIcon {
        iconIndex.icon(ledgerID: ledgerID, sourceID: sourceID, name: name, kind: kind)
    }

    func matchingCategory(kind: EntryKind, ledgerID: UUID?, sourceIdentifier: String?, name: String) -> TransactionCategorySnapshot? {
        let roots = roots(kind: kind, ledgerID: ledgerID)
        let children = roots.flatMap(children(of:))
        let pool = roots + children
        if let sourceIdentifier {
            return pool.first(where: { $0.sourceIdentifier == sourceIdentifier })
        }
        return pool.first(where: { $0.name == name })
    }

    private func rebuildIndexes(from snapshots: [TransactionCategorySnapshot]) {
        var roots: [String: [TransactionCategorySnapshot]] = [:]
        var children: [CategoryIconIndex.Source: [TransactionCategorySnapshot]] = [:]
        let visible = snapshots.filter { !$0.isArchived }

        for kind in [EntryKind.expense, .income] {
            let scoped = Dictionary(grouping: snapshots.filter { $0.kind == kind }, by: \.ledgerID)
            var all: [TransactionCategorySnapshot] = []
            for (ledgerID, categories) in scoped {
                let ledgerRoots = rootCategories(in: categories)
                if let ledgerID { roots[rootKey(kind: kind, ledgerID: ledgerID)] = ledgerRoots }
                all.append(contentsOf: ledgerRoots)
            }
            roots[rootKey(kind: kind, ledgerID: nil)] = all.sorted { $0.sortOrder < $1.sortOrder }
        }

        for category in visible {
            guard let parent = category.parentSourceIdentifier else { continue }
            children[.init(ledgerID: category.ledgerID, sourceID: parent), default: []].append(category)
        }
        for key in children.keys {
            children[key]?.sort { $0.sortOrder < $1.sortOrder }
        }

        rootCategories = roots
        childCategories = children
    }

    private func rootCategories(in matching: [TransactionCategorySnapshot]) -> [TransactionCategorySnapshot] {
        let identifiers = Set(matching.compactMap(\.sourceIdentifier))
        return matching.filter { category in
            !category.isArchived && (category.parentSourceIdentifier.map { !identifiers.contains($0) } ?? true)
        }.sorted { $0.sortOrder < $1.sortOrder }
    }

    private func rootKey(kind: EntryKind, ledgerID: UUID?) -> String {
        "\(kind.rawValue)|\(ledgerID?.uuidString ?? "*")"
    }
}

@Observable
@MainActor
final class TransactionComposer {
    var isPresented = false
    var preferredAccountID: UUID?

    func presentNew(accountID: UUID? = nil) {
        preferredAccountID = accountID
        PerformanceTrace.beginComposerOpen()
        withAnimation(Self.presentationAnimation) {
            isPresented = true
        }
    }

    func close() {
        withAnimation(Self.presentationAnimation) {
            isPresented = false
        }
    }

    static let presentationAnimation = Animation.interactiveSpring(response: 0.32, dampingFraction: 0.92)
}

struct TransactionComposerHost: View {
    @Environment(TransactionComposer.self) private var composer

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black
                    .opacity(composer.isPresented ? 0.18 : 0)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                if composer.isPresented {
                    TransactionEditorView(
                        preferredAccountID: composer.preferredAccountID,
                        onDismiss: { composer.close() }
                    )
                    .transition(.move(edge: .bottom))
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .ignoresSafeArea()
        .allowsHitTesting(composer.isPresented)
    }
}
