import Foundation
import SwiftData

enum LedgerCategorySeeder {
    struct Group {
        let kind: EntryKind
        let name: String
        let asset: String
        let children: [(name: String, asset: String)]

        init(_ kind: EntryKind, _ name: String, _ asset: String, _ children: [(String, String)]) {
            self.kind = kind
            self.name = name
            self.asset = asset
            self.children = children
        }
    }

    static let groups: [Group] = [
        .init(.expense, "食品酒水", "food_89", [
            ("伙食费", "food_23"),
            ("早餐", "food_5"),
            ("午餐", "food_30"),
            ("晚餐", "food_72"),
            ("水果", "food_41"),
            ("零食", "food_52"),
            ("买菜", "food_46"),
            ("柴米油盐", "food_20"),
            ("甜品饮水", "food_15"),
            ("外出美食", "food_11")
        ]),
        .init(.expense, "居家生活", "icon_97", [
            ("房租", "finance_3"),
            ("物业费", "icon_97"),
            ("电费", "daily_13"),
            ("水费", "icon_59"),
            ("燃气费", "daily_20"),
            ("电视费", "digital_12"),
            ("维修费", "维修"),
            ("快递费", "daily_14")
        ]),
        .init(.expense, "交流通讯", "icon_91", [
            ("手机话费", "digital_6"),
            ("网费", "work_7"),
            ("座机费", "icon_91")
        ]),
        .init(.expense, "休闲娱乐", "icon_115", [
            ("彩票", "彩票"),
            ("棋牌", "game_16"),
            ("按摩", "beauty_33"),
            ("话剧", "custom_drama"),
            ("K歌", "custom_mic"),
            ("网游", "game_2"),
            ("运动", "icon_99"),
            ("电影", "game_5"),
            ("演唱会", "custom_mic"),
            ("温泉洗浴", "custom_hotspring"),
            ("其他娱乐", "icon_115"),
            ("聚会", "icon_36"),
            ("理发", "beauty_32")
        ]),
        .init(.expense, "人情费用", "icon_130", [
            ("红包", "礼金"),
            ("白事", "custom_funeral"),
            ("升学", "书籍"),
            ("满月", "icon_124"),
            ("寿辰", "icon_22"),
            ("婚嫁", "icon_129"),
            ("乔迁", "icon_97"),
            ("孝敬长辈", "icon_126"),
            ("请客", "icon_36"),
            ("伴手礼", "礼物")
        ]),
        .init(.expense, "出差旅游", "travel_2", [
            ("餐饮费", "food_54"),
            ("交通费", "travel_4"),
            ("住宿费", "icon_95"),
            ("娱乐费", "game_5"),
            ("出行用品", "travel_2"),
            ("其他消费", "icon_2"),
            ("景点", "icon_94"),
            ("船票", "custom_ferry")
        ]),
        .init(.expense, "行车交通", "icon_80", [
            ("地铁", "icon_86"),
            ("公交", "icon_151"),
            ("保养", "custom_car_care"),
            ("保险", "health_12"),
            ("违章罚款", "finance_13"),
            ("停车", "custom_parking"),
            ("维修", "维修"),
            ("驾照", "custom_license"),
            ("单车", "icon_155"),
            ("加油", "custom_fuel"),
            ("租车", "car_1"),
            ("飞机", "icon_82"),
            ("火车", "icon_84"),
            ("打车", "icon_83")
        ]),
        .init(.expense, "购物消费", "icon_121", [
            ("日常用品", "daily_35"),
            ("电子数码", "digital_6"),
            ("美妆护肤", "护肤"),
            ("洗护用品", "daily_23"),
            ("衣裤鞋帽", "icon_146"),
            ("超市购物", "shop_3"),
            ("书报杂志", "书籍"),
            ("运动器械", "icon_154"),
            ("厨房用品", "food_66"),
            ("家居饰品", "daily_79"),
            ("珠宝首饰", "icon_40"),
            ("宠物支出", "icon_144"),
            ("办公用品", "work_15"),
            ("家具家电", "icon_64"),
            ("清洁用品", "daily_32"),
            ("汽车用品", "car_1"),
            ("家用纺织", "daily_35"),
            ("美发美甲", "beauty_2"),
            ("会员充值", "game_8")
        ]),
        .init(.expense, "医疗教育", "health_1", [
            ("治疗费", "health_9"),
            ("药品费", "health_15"),
            ("住院费", "icon_112"),
            ("护理费", "health_1"),
            ("学费", "教育")
        ]),
        .init(.expense, "其他杂项", "icon_2", [
            ("烂账损失", "custom_bad_debt"),
            ("意外丢失", "custom_lost"),
            ("其他支出", "import_outcome_default_icon")
        ]),
        .init(.expense, "装修费用", "维修", [
            ("装修材料", "custom_materials"),
            ("装修人工", "维修"),
            ("家电家具", "icon_64"),
            ("装修装饰", "daily_79"),
            ("装修其他", "维修")
        ]),
        .init(.expense, "金融保险", "health_12", [
            ("车贷手续", "finance_2"),
            ("汽车首付", "car_1"),
            ("车贷", "icon_80"),
            ("投资亏损", "finance_7"),
            ("人身保险", "health_12"),
            ("按揭还款", "finance_3"),
            ("银行手续", "finance_2"),
            ("利息支出", "finance_13"),
            ("房屋首付", "finance_3"),
            ("房贷", "finance_3"),
            ("房贷手续", "finance_2"),
            ("税费", "finance_9"),
            ("赔偿罚款", "finance_13"),
            ("消费税收", "finance_9")
        ]),
        .init(.expense, "其他", "icon_2", [
            ("零花钱", "icon_3"),
            ("积分", "game_6")
        ]),
        .init(.expense, "筹备婚礼", "icon_41", [
            ("婚纱照", "icon_72"),
            ("西服婚纱", "icon_54"),
            ("婚鞋佩饰", "icon_55"),
            ("婚戒五金", "icon_41"),
            ("婚礼物料", "icon_134"),
            ("火车票", "icon_84"),
            ("入住酒店", "icon_95"),
            ("四大金刚", "icon_130")
        ]),
        .init(.income, "职业收入", "icon_78", [
            ("加班收入", "custom_overtime"),
            ("利息收入", "finance_12"),
            ("工资收入", "icon_14"),
            ("兼职收入", "兼职"),
            ("理财收入", "finance_1"),
            ("奖金收入", "icon_13")
        ]),
        .init(.income, "人情收礼", "礼物", [
            ("节日红包", "礼金"),
            ("满月收礼", "icon_124"),
            ("白事收礼", "custom_funeral"),
            ("婚嫁收礼", "礼物"),
            ("乔迁收礼", "icon_97"),
            ("升学收礼", "书籍"),
            ("寿辰收礼", "icon_22")
        ]),
        .init(.income, "其他收入", "icon_6", [
            ("礼金收入", "礼金"),
            ("中奖收入", "彩票"),
            ("经营所得", "shop_2"),
            ("意外来钱", "icon_5"),
            ("租房补贴", "daily_19"),
            ("冲账", "退款"),
            ("保险理赔", "finance_16"),
            ("闲置回收", "finance_19"),
            ("A款", "finance_2"),
            ("考试补贴", "教育")
        ]),
    ]

    static func seedDefaultCategories(for ledger: Ledger, in context: ModelContext) {
        insertMissing(for: ledger, existing: [], in: context)
    }

    static func supplement(for ledger: Ledger, kind: EntryKind? = nil, in context: ModelContext) throws -> Int {
        let inserted = insertMissing(for: ledger, existing: ledger.categories, kind: kind, in: context)
        if !inserted.isEmpty { try ChangeJournal.saveCategories(inserted, in: context) }
        return inserted.count
    }

    @discardableResult
    private static func insertMissing(
        for ledger: Ledger, existing: [LedgerCategory], kind: EntryKind? = nil, in context: ModelContext
    ) -> [LedgerCategory] {
        var inserted: [LedgerCategory] = []
        let usedIDs = Set(existing.compactMap(\.sourceIdentifier))
        for group in groups where kind == nil || group.kind == kind {
            let roots = existing.filter { $0.kind == group.kind && $0.sourceLevel == 0 && $0.parentSourceIdentifier == nil }
            let matches = roots.filter { CategorySymbolResolver.clean($0.name) == group.name }
            let rootID = "default:\(ledger.id.uuidString):\(group.kind.rawValue):\(group.name)"
            let root: LedgerCategory
            if matches.isEmpty {
                root = insert(group.name, group.asset, kind: group.kind, id: availableID(rootID, usedIDs: usedIDs), parentID: nil,
                              order: nextOrder(for: roots + inserted.filter { $0.kind == group.kind && $0.sourceLevel == 0 }),
                              ledger: ledger, in: context)
                inserted.append(root)
            } else {
                guard matches.count == 1, let match = matches.first, !match.isArchived else { continue }
                root = match
            }
            guard let parentID = root.sourceIdentifier else { continue }
            let children = existing.filter { $0.kind == group.kind && $0.parentSourceIdentifier == parentID && $0.sourceLevel == 1 }
            let names = Set(children.map { CategorySymbolResolver.clean($0.name) })
            var order = nextOrder(for: children)
            for child in group.children {
                let childID = "\(rootID):\(child.name)"
                guard !names.contains(child.name) else { continue }
                let added = insert(child.name, child.asset, kind: group.kind, id: availableID(childID, usedIDs: usedIDs), parentID: parentID,
                                   order: order, ledger: ledger, in: context)
                inserted.append(added)
                if order < Int.max { order += 1 }
            }
        }
        return inserted
    }

    private static func availableID(_ preferred: String, usedIDs: Set<String>) -> String {
        usedIDs.contains(preferred) ? "\(preferred):\(UUID().uuidString)" : preferred
    }

    private static func nextOrder(for siblings: [LedgerCategory]) -> Int {
        let last = siblings.map(\.sortOrder).max() ?? -1
        return last == Int.max ? last : last + 1
    }

    private static func insert(
        _ name: String, _ asset: String, kind: EntryKind, id: String, parentID: String?,
        order: Int, ledger: Ledger, in context: ModelContext
    ) -> LedgerCategory {
        let category = LedgerCategory(
            sourceIdentifier: id, parentSourceIdentifier: parentID, sourceLevel: parentID == nil ? 0 : 1,
            name: name, kind: kind, systemSymbol: "asset:\(asset)", colorHex: color(for: kind), sortOrder: order, ledger: ledger
        )
        context.insert(category)
        return category
    }

    static func color(for kind: EntryKind) -> String {
        kind == .income ? "F66052" : "27C76F"
    }

    // Frozen phase-two defaults used to recognize pristine stores.
    private static let phaseTwoGroups: [Group] = [
        .init(.expense, "食品酒水", "food_89", [
            ("早餐", "food_5"),
            ("午餐", "food_30"),
            ("晚餐", "food_72"),
            ("水果零食", "food_41"),
            ("买菜", "food_46"),
            ("甜品饮水", "food_15"),
            ("烟酒茶", "icon_35"),
            ("柴米油盐", "food_20")
        ]),
        .init(.expense, "衣服饰品", "icon_146", [
            ("衣服裤子", "icon_146"),
            ("鞋帽包包", "icon_55"),
            ("化妆饰品", "icon_46"),
            ("珠宝首饰", "icon_40"),
            ("美发美甲", "beauty_2")
        ]),
        .init(.expense, "居家物业", "icon_97", [
            ("房租", "finance_3"),
            ("水电煤气", "daily_5"),
            ("日常用品", "daily_35"),
            ("物业管理", "住房"),
            ("维修保养", "维修"),
            ("家具家电", "icon_64"),
            ("家居饰品", "daily_79")
        ]),
        .init(.expense, "行车交通", "icon_80", [
            ("公共交通", "icon_151"),
            ("打车租车", "icon_83"),
            ("私家车", "icon_80"),
            ("火车票", "icon_84"),
            ("机票", "travel_4"),
            ("单车", "icon_155")
        ]),
        .init(.expense, "交流通讯", "icon_91", [
            ("手机费", "icon_91"),
            ("上网费", "work_7"),
            ("邮寄费", "daily_14"),
            ("电子数码", "digital_6"),
            ("应用软件", "digital_1")
        ]),
        .init(.expense, "休闲娱乐", "icon_115", [
            ("休闲玩乐", "icon_115"),
            ("运动健身", "icon_98"),
            ("度假旅游", "travel_2"),
            ("影视", "game_5"),
            ("会员充值", "game_8")
        ]),
        .init(.expense, "学习进修", "教育", [
            ("书报杂志", "书籍"),
            ("培训进修", "教育"),
            ("考试报名", "教育")
        ]),
        .init(.expense, "人情往来", "icon_127", [
            ("送礼请客", "礼物"),
            ("孝敬长辈", "icon_126"),
            ("红包礼金", "礼金"),
            ("慈善捐助", "捐赠")
        ]),
        .init(.expense, "医疗保健", "health_7", [
            ("药品费", "health_15"),
            ("治疗费", "health_9"),
            ("体检", "health_3"),
            ("疫苗", "icon_113")
        ]),
        .init(.expense, "金融保险", "health_12", [
            ("人身保险", "health_12"),
            ("银行手续", "finance_2"),
            ("税费", "finance_9"),
            ("投资亏损", "finance_7")
        ]),
        .init(.expense, "其他杂项", "icon_2", [
            ("其他支出", "icon_2"),
            ("赔偿罚款", "finance_13")
        ]),
        .init(.income, "职业收入", "icon_78", [
            ("工资收入", "icon_14"),
            ("奖金收入", "icon_13"),
            ("兼职收入", "兼职"),
            ("加班收入", "digital_12"),
            ("福利收入", "福利")
        ]),
        .init(.income, "其他收入", "icon_6", [
            ("理财收入", "finance_1"),
            ("红包", "红包"),
            ("利息收入", "finance_12"),
            ("退税", "退款"),
            ("保险理赔", "finance_16"),
            ("中奖收入", "icon_7"),
            ("经营所得", "shop_2"),
            ("闲置回收", "finance_19"),
            ("补贴", "daily_19")
        ])
    ]

    // The previous seed is used only to identify a pristine installation.
    struct PreviousSeed {
        let id: String
        let name: String
        let symbol: String
        let kind: EntryKind
        let order: Int
        var parentID: String? = nil
    }

    static let previousSeeds: [PreviousSeed] = {
        let expense = [
            ("food", "餐饮", "fork.knife"), ("shopping", "购物", "bag"), ("clothing", "服饰", "tshirt"),
            ("daily", "日用", "cart"), ("digital", "数码", "iphone"), ("housing", "住房", "house"),
            ("transport", "交通", "car"), ("entertainment", "娱乐", "gamecontroller"),
            ("medical", "医疗", "cross.case"), ("travel", "旅行", "airplane")
        ]
        let income = [
            ("salary", "工资", "banknote"), ("bonus", "奖金", "gift"), ("part-time", "兼职", "briefcase"),
            ("investment", "投资", "chart.line.uptrend.xyaxis"), ("other", "其他收入", "plus.circle")
        ]
        let roots = [(EntryKind.expense, expense), (.income, income)].flatMap { kind, values in
            values.enumerated().map { index, value in
                PreviousSeed(id: "default:\(kind.rawValue):\(value.0)", name: value.1, symbol: value.2, kind: kind, order: index)
            }
        }
        let children = ["三餐", "零食", "水果", "蔬菜"].enumerated().map { index, name in
            PreviousSeed(id: "default:expense:food:\(index)", name: name, symbol: "fork.knife", kind: .expense,
                         order: index, parentID: "default:expense:food")
        }
        return roots + children
    }()

    static func phaseTwoSeeds(for ledgerID: UUID) -> [PreviousSeed] {
        [EntryKind.expense, .income].flatMap { kind in
            phaseTwoGroups.filter { $0.kind == kind }.enumerated().flatMap { order, group in
                let rootID = "default:\(ledgerID.uuidString):\(kind.rawValue):\(group.name)"
                return [PreviousSeed(id: rootID, name: group.name, symbol: "asset:\(group.asset)", kind: kind, order: order)]
                    + group.children.enumerated().map { childOrder, child in
                        PreviousSeed(id: "\(rootID):\(child.name)", name: child.name, symbol: "asset:\(child.asset)",
                                     kind: kind, order: childOrder, parentID: rootID)
                    }
            }
        }
    }

    private static func matchesPristineSeed(_ categories: [LedgerCategory], expected: [PreviousSeed]) -> Bool {
        let bySource = Dictionary(grouping: categories, by: \.sourceIdentifier)
        return expected.allSatisfy { seed in
            guard let matches = bySource[seed.id], matches.count == 1, let category = matches.first else { return false }
            return category.parentSourceIdentifier == seed.parentID
                && category.sourceLevel == (seed.parentID == nil ? 0 : 1) && category.sourceType == 0
                && category.name == seed.name && category.systemSymbol == seed.symbol && category.kind == seed.kind
                && category.colorHex == color(for: seed.kind) && category.sortOrder == seed.order && !category.isArchived
        }
    }

    static func refreshPristineDefault(in context: ModelContext) throws {
        let defaultID = "lovetool:default"
        let defaults = try context.fetch(FetchDescriptor<Ledger>()).filter(\.isDefault)
        let marked = defaults.filter { $0.sourceIdentifier == defaultID }
        guard let ledger = marked.count == 1 ? marked.first : (defaults.count == 1 ? defaults.first : nil),
              !ledger.isArchived else { return }
        let categories = ledger.categories
        let expected: [PreviousSeed]
        switch categories.count {
        case previousSeeds.count: expected = previousSeeds
        case 80: expected = phaseTwoSeeds(for: ledger.id)
        default: return
        }
        guard matchesPristineSeed(categories, expected: expected) else { return }
        let id = ledger.id
        let rules = FetchDescriptor<RecurringRule>(predicate: #Predicate { $0.ledger?.id == id || $0.ledger == nil })
        guard try LedgerScope.fetchVisibleEntryCount(for: ledger, in: context) == 0, try context.fetchCount(rules) == 0 else { return }
        let inserted = insertMissing(for: ledger, existing: [], in: context)
        try ChangeJournal.saveCategories(inserted, deleting: categories, in: context)
    }
}
