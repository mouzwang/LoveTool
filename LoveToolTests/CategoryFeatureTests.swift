import SwiftData
import UIKit
import XCTest
@testable import LoveTool

@MainActor
final class CategoryFeatureTests: XCTestCase {
    private let approvedTree = """
    expense|食品酒水=food_89|伙食费=food_23|早餐=food_5|午餐=food_30|晚餐=food_72|水果=food_41|零食=food_52|买菜=food_46|柴米油盐=food_20|甜品饮水=food_15|外出美食=food_11
    expense|居家生活=icon_97|房租=finance_3|物业费=icon_97|电费=daily_13|水费=icon_59|燃气费=daily_20|电视费=digital_12|维修费=维修|快递费=daily_14
    expense|交流通讯=icon_91|手机话费=digital_6|网费=work_7|座机费=icon_91
    expense|休闲娱乐=icon_115|彩票=彩票|棋牌=game_16|按摩=beauty_33|话剧=custom_drama|K歌=custom_mic|网游=game_2|运动=icon_99|电影=game_5|演唱会=custom_mic|温泉洗浴=custom_hotspring|其他娱乐=icon_115|聚会=icon_36|理发=beauty_32
    expense|人情费用=icon_130|红包=礼金|白事=custom_funeral|升学=书籍|满月=icon_124|寿辰=icon_22|婚嫁=icon_129|乔迁=icon_97|孝敬长辈=icon_126|请客=icon_36|伴手礼=礼物
    expense|出差旅游=travel_2|餐饮费=food_54|交通费=travel_4|住宿费=icon_95|娱乐费=game_5|出行用品=travel_2|其他消费=icon_2|景点=icon_94|船票=custom_ferry
    expense|行车交通=icon_80|地铁=icon_86|公交=icon_151|保养=custom_car_care|保险=health_12|违章罚款=finance_13|停车=custom_parking|维修=维修|驾照=custom_license|单车=icon_155|加油=custom_fuel|租车=car_1|飞机=icon_82|火车=icon_84|打车=icon_83
    expense|购物消费=icon_121|日常用品=daily_35|电子数码=digital_6|美妆护肤=护肤|洗护用品=daily_23|衣裤鞋帽=icon_146|超市购物=shop_3|书报杂志=书籍|运动器械=icon_154|厨房用品=food_66|家居饰品=daily_79|珠宝首饰=icon_40|宠物支出=icon_144|办公用品=work_15|家具家电=icon_64|清洁用品=daily_32|汽车用品=car_1|家用纺织=daily_35|美发美甲=beauty_2|会员充值=game_8
    expense|医疗教育=health_1|治疗费=health_9|药品费=health_15|住院费=icon_112|护理费=health_1|学费=教育
    expense|其他杂项=icon_2|烂账损失=custom_bad_debt|意外丢失=custom_lost|其他支出=import_outcome_default_icon
    expense|装修费用=维修|装修材料=custom_materials|装修人工=维修|家电家具=icon_64|装修装饰=daily_79|装修其他=维修
    expense|金融保险=health_12|车贷手续=finance_2|汽车首付=car_1|车贷=icon_80|投资亏损=finance_7|人身保险=health_12|按揭还款=finance_3|银行手续=finance_2|利息支出=finance_13|房屋首付=finance_3|房贷=finance_3|房贷手续=finance_2|税费=finance_9|赔偿罚款=finance_13|消费税收=finance_9
    expense|其他=icon_2|零花钱=icon_3|积分=game_6
    expense|筹备婚礼=icon_41|婚纱照=icon_72|西服婚纱=icon_54|婚鞋佩饰=icon_55|婚戒五金=icon_41|婚礼物料=icon_134|火车票=icon_84|入住酒店=icon_95|四大金刚=icon_130
    income|职业收入=icon_78|加班收入=custom_overtime|利息收入=finance_12|工资收入=icon_14|兼职收入=兼职|理财收入=finance_1|奖金收入=icon_13
    income|人情收礼=礼物|节日红包=礼金|满月收礼=icon_124|白事收礼=custom_funeral|婚嫁收礼=礼物|乔迁收礼=icon_97|升学收礼=书籍|寿辰收礼=icon_22
    income|其他收入=icon_6|礼金收入=礼金|中奖收入=彩票|经营所得=shop_2|意外来钱=icon_5|租房补贴=daily_19|冲账=退款|保险理赔=finance_16|闲置回收=finance_19|A款=finance_2|考试补贴=教育
    """

    private func container() throws -> ModelContainer {
        try ModelContainer(for: Schema(versionedSchema: LedgerSchemaV4.self),
                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    private func oldDefault(in context: ModelContext, phaseTwo: Bool = false) throws -> Ledger {
        let ledger = Ledger(name: "默认账本", currencyCode: "CNY")
        context.insert(ledger)
        let seeds = phaseTwo ? LedgerCategorySeeder.phaseTwoSeeds(for: ledger.id) : LedgerCategorySeeder.previousSeeds
        for seed in seeds {
            context.insert(LedgerCategory(
                sourceIdentifier: seed.id, parentSourceIdentifier: seed.parentID, sourceLevel: seed.parentID == nil ? 0 : 1,
                name: seed.name, kind: seed.kind, systemSymbol: seed.symbol, colorHex: LedgerCategorySeeder.color(for: seed.kind),
                sortOrder: seed.order, ledger: ledger
            ))
        }
        try context.save()
        return ledger
    }

    private func assertDefaults(_ categories: [LedgerCategory], ledgerID: UUID, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(categories.count, 162, file: file, line: line)
        XCTAssertEqual(categories.filter { $0.sourceLevel == 0 }.count, 17, file: file, line: line)
        XCTAssertEqual(categories.filter { $0.kind == .income }.count, 26, file: file, line: line)
        XCTAssertEqual(Set(categories.compactMap(\.sourceIdentifier)).count, 162, file: file, line: line)
        let roots = Set(categories.filter { $0.sourceLevel == 0 }.compactMap(\.sourceIdentifier))
        XCTAssertTrue(categories.allSatisfy {
            $0.sourceIdentifier?.contains(ledgerID.uuidString) == true
                && $0.systemSymbol.hasPrefix("asset:")
                && CategoryIconCatalog.keys.contains(String($0.systemSymbol.dropFirst(6)))
                && ($0.parentSourceIdentifier.map(roots.contains) ?? ($0.sourceLevel == 0))
        }, file: file, line: line)
        XCTAssertTrue(["早餐", "午餐", "晚餐"].allSatisfy { name in categories.contains { $0.name == name } }, file: file, line: line)
        let actual = [EntryKind.expense, .income].flatMap { kind in
            categories.filter { $0.kind == kind && $0.sourceLevel == 0 }.sorted { $0.sortOrder < $1.sortOrder }.map { root in
                let children = categories.filter { $0.kind == kind && $0.parentSourceIdentifier == root.sourceIdentifier }
                    .sorted { $0.sortOrder < $1.sortOrder }
                return ([kind.rawValue] + ([root] + children).map {
                    "\($0.name)=\($0.systemSymbol.replacingOccurrences(of: "asset:", with: ""))"
                }).joined(separator: "|")
            }
        }.joined(separator: "\n")
        XCTAssertEqual(actual, approvedTree, file: file, line: line)
    }

    func testFirstLaunchAndStandardCreationShareDefaults() async throws {
        let store = try container()
        await AppBootstrapper.prepare(in: store)
        let context = ModelContext(store)
        let first = try XCTUnwrap(context.fetch(FetchDescriptor<Ledger>()).first)
        assertDefaults(first.categories, ledgerID: first.id)
        let second = ActiveLedgerManager.shared.createLedger(name: first.name, in: context, switchImmediately: false)
        assertDefaults(second.categories, ledgerID: second.id)
        XCTAssertEqual(Set(first.categories.map(\.systemSymbol)), Set(second.categories.map(\.systemSymbol)))
        let catalog = TransactionCatalog()
        catalog.refresh(from: context)
        let firstFood = try XCTUnwrap(catalog.roots(kind: .expense, ledgerID: first.id).first)
        XCTAssertEqual(catalog.children(of: firstFood).count, 10)
        XCTAssertTrue(catalog.children(of: firstFood).allSatisfy { $0.ledgerID == first.id })
    }

    func testPristineDefaultRefreshesInPlaceOnce() async throws {
        let store = try container()
        let id = try oldDefault(in: store.mainContext).id
        await AppBootstrapper.prepare(in: store)
        await AppBootstrapper.prepare(in: store)
        let fresh = ModelContext(store)
        let ledger = try XCTUnwrap(fresh.fetch(FetchDescriptor<Ledger>()).first)
        XCTAssertEqual(ledger.id, id)
        assertDefaults(ledger.categories, ledgerID: id)
        let events = try fresh.fetch(FetchDescriptor<ChangeEvent>())
        XCTAssertEqual(events.filter { $0.entityType == .category && $0.op == .upsert }.count, 162)
        XCTAssertEqual(events.filter { $0.entityType == .category && $0.op == .delete }.count, 19)
    }

    func testPhaseTwoDefaultRefreshesInPlaceOnce() async throws {
        let store = try container()
        let id = try oldDefault(in: store.mainContext, phaseTwo: true).id
        await AppBootstrapper.prepare(in: store)
        await AppBootstrapper.prepare(in: store)
        let fresh = ModelContext(store)
        let ledger = try XCTUnwrap(fresh.fetch(FetchDescriptor<Ledger>()).first)
        XCTAssertEqual(ledger.id, id)
        assertDefaults(ledger.categories, ledgerID: id)
        let events = try fresh.fetch(FetchDescriptor<ChangeEvent>())
        XCTAssertEqual(events.filter { $0.entityType == .category && $0.op == .upsert }.count, 162)
        XCTAssertEqual(events.filter { $0.entityType == .category && $0.op == .delete }.count, 80)
    }

    func testNonPristineDefaultStaysIntact() async throws {
        let scenarios: [(ModelContext, Ledger) -> Void] = [
            { context, ledger in context.insert(LedgerEntry(kind: .expense, amountMinor: 1, categoryName: "三餐", ledger: ledger)) },
            { context, ledger in context.insert(RecurringRule(name: "合成规则", kind: .expense, amountMinor: 1,
                                                             categoryName: "三餐", accountName: "合成账户", ledger: ledger)) },
            { _, ledger in ledger.categories.first?.isArchived = true },
            { _, ledger in ledger.categories.first?.sortOrder = 999 },
            { _, ledger in ledger.categories.first?.name = "自定义分类" },
            { _, ledger in ledger.categories.first?.systemSymbol = "sf:star" },
            { context, ledger in context.insert(LedgerCategory(name: "自定义分类", kind: .expense,
                systemSymbol: "receipt", colorHex: "27C76F", sortOrder: 25, ledger: ledger)) }
        ]
        for phaseTwo in [false, true] {
            for scenario in scenarios {
                let store = try container()
                let context = store.mainContext
                let old = try oldDefault(in: context, phaseTwo: phaseTwo)
                scenario(context, old)
                try context.save()
                let before = Set(old.categories.map(ChangeJournal.snapshot(for:)))
                await AppBootstrapper.prepare(in: store)
                let after = try ModelContext(store).fetch(FetchDescriptor<LedgerCategory>())
                XCTAssertEqual(Set(after.map(ChangeJournal.snapshot(for:))), before)
            }
        }
    }

    func testSupplementIsIdempotentAndKeepsExistingAndArchivedPaths() throws {
        let store = try container()
        let context = store.mainContext
        let ledger = Ledger(name: "补全测试", currencyCode: "CNY")
        let root = LedgerCategory(sourceIdentifier: "retained-root", name: "食品酒水", kind: .expense,
                                  systemSymbol: "sf:fork.knife", colorHex: "123456", sortOrder: 3, ledger: ledger)
        let leaf = LedgerCategory(sourceIdentifier: "retained-leaf", parentSourceIdentifier: root.sourceIdentifier,
                                  sourceLevel: 1, name: "早餐", kind: .expense, systemSymbol: "asset:food_14",
                                  colorHex: "123456", sortOrder: 7, isArchived: true, ledger: ledger)
        context.insert(ledger); context.insert(root); context.insert(leaf)
        try context.save()
        XCTAssertEqual(try LedgerCategorySeeder.supplement(for: ledger, in: context), 160)
        XCTAssertEqual(try LedgerCategorySeeder.supplement(for: ledger, in: context), 0)
        XCTAssertEqual(root.systemSymbol, "sf:fork.knife")
        XCTAssertEqual(leaf.systemSymbol, "asset:food_14")
        XCTAssertTrue(leaf.isArchived)
        XCTAssertTrue(ledger.categories.contains { $0.name == "午餐" && $0.parentSourceIdentifier == "retained-root" })
    }

    func testSupplementRestoresMissingPathsAfterSeedRenames() throws {
        let store = try container()
        let context = store.mainContext
        let ledger = Ledger(name: "补全测试", currencyCode: "CNY")
        context.insert(ledger)
        LedgerCategorySeeder.seedDefaultCategories(for: ledger, in: context)
        let lunch = try XCTUnwrap(ledger.categories.first { $0.name == "午餐" })
        let wedding = try XCTUnwrap(ledger.categories.first { $0.name == "筹备婚礼" })
        let originalLunchID = lunch.sourceIdentifier
        let originalWeddingID = wedding.sourceIdentifier
        lunch.name = "午饭"
        wedding.name = "自定义婚礼"
        try context.save()

        XCTAssertEqual(try LedgerCategorySeeder.supplement(for: ledger, in: context), 10)
        XCTAssertEqual(try LedgerCategorySeeder.supplement(for: ledger, in: context), 0)
        XCTAssertEqual(lunch.sourceIdentifier, originalLunchID)
        XCTAssertEqual(wedding.sourceIdentifier, originalWeddingID)
        let newLunch = try XCTUnwrap(ledger.categories.first { $0.name == "午餐" })
        let newWedding = try XCTUnwrap(ledger.categories.first { $0.name == "筹备婚礼" })
        XCTAssertEqual(newLunch.parentSourceIdentifier, lunch.parentSourceIdentifier)
        XCTAssertNotEqual(newLunch.sourceIdentifier, originalLunchID)
        XCTAssertNotEqual(newWedding.sourceIdentifier, originalWeddingID)
        XCTAssertEqual(ledger.categories.filter { $0.parentSourceIdentifier == newWedding.sourceIdentifier }.count, 8)
    }

    func testCatalogIncludesAllAssetKeysAndDeduplicatesSearchAliases() {
        let keys = CategoryIconCatalog.keys
        let results = CategoryIconCatalog.results(for: "")
        XCTAssertEqual(keys.count, 155)
        XCTAssertEqual(CategoryIconCatalog.groups.count, 13)
        XCTAssertEqual(results.count, 145)
        XCTAssertEqual(Set(results.map(\.id)), Set(keys.map(CategoryIconCatalog.canonicalKey(for:))))
        XCTAssertEqual(Set(keys.filter {
            UIImage(named: $0) != nil || Bundle.main.url(forResource: $0, withExtension: "png") != nil
        }), keys)
        XCTAssertTrue(CategoryIconCatalog.results(for: "公车").contains { $0.id == "icon_151" })
        XCTAssertTrue(CategoryIconCatalog.results(for: "机票").contains { $0.id == "travel_4" })
        XCTAssertEqual(Set(CategoryIconCatalog.results(for: "红包").map(\.id)).intersection(["红包", "礼金"]), ["红包", "礼金"])
        XCTAssertEqual(CategoryIconCatalog.results(for: "icon_54").map(\.id), ["icon_129"])
    }

    func testAllApprovedPathsResolveForImportAndNewIconsAreSearchable() {
        for group in LedgerCategorySeeder.groups {
            let root = CategoryPath(kind: group.kind, parent: nil, name: group.name)
            XCTAssertEqual(CategorySymbolResolver.importAsset(for: root), group.asset)
            for child in group.children {
                let path = CategoryPath(kind: group.kind, parent: group.name, name: child.name)
                XCTAssertEqual(CategorySymbolResolver.importAsset(for: path), child.asset, "\(group.name) / \(child.name)")
            }
        }
        let search = ["加油": "custom_fuel", "停车": "custom_parking", "话剧": "custom_drama",
                      "驾驶证": "custom_license", "卡拉OK": "custom_mic", "坏账": "custom_bad_debt"]
        for (query, key) in search {
            XCTAssertTrue(CategoryIconCatalog.results(for: query).contains { $0.id == key }, query)
        }
    }

    func testExplicitIconOverridesLegacyMappings() {
        func icon(_ stored: String) -> CategoryIcon {
            CategorySymbolResolver.icon(for: "水果", parentName: nil, sourceIdentifier: nil, storedSymbol: stored, kind: .expense)
        }
        XCTAssertEqual(icon("asset:food_5").assetName, "food_5")
        XCTAssertEqual(icon("sf:star").systemSymbol, "star")
        XCTAssertNil(icon("sf:star").assetName)
        XCTAssertEqual(icon("fork.knife").assetName, "icon_26")
        XCTAssertEqual(icon("asset:unavailable").systemSymbol, "receipt")
        XCTAssertNil(icon("asset:unavailable").assetName)
    }

    func testCatalogAndGlobalSearchUseLedgerScopedSourceBeforeName() async throws {
        let store = try container(), context = store.mainContext
        let a = Ledger(name: "合成甲", currencyCode: "CNY"), b = Ledger(name: "合成乙", currencyCode: "CNY")
        context.insert(a); context.insert(b)
        for (ledger, asset, disabled) in [(a, "food_5", true), (b, "food_30", false)] {
            context.insert(LedgerCategory(sourceIdentifier: "legacy-shared-source", name: "同名图标", kind: .expense,
                systemSymbol: "asset:\(asset)", colorHex: "27C76F", sortOrder: 0, isArchived: disabled, ledger: ledger))
            context.insert(LedgerEntry(categorySourceIdentifier: "legacy-shared-source", kind: .expense,
                amountMinor: 100, categoryName: "同名图标", ledger: ledger))
        }
        context.insert(LedgerCategory(sourceIdentifier: "archived-branch-child", parentSourceIdentifier: "legacy-shared-source",
            sourceLevel: 1, name: "停用父类下的子类", kind: .expense, systemSymbol: "asset:food_72",
            colorHex: "27C76F", sortOrder: 0, ledger: a))
        try context.save()
        let catalog = TransactionCatalog()
        catalog.refresh(from: context)
        XCTAssertTrue(catalog.roots(kind: .expense, ledgerID: a.id).isEmpty)
        XCTAssertEqual(catalog.roots(kind: .expense, ledgerID: b.id).count, 1)
        XCTAssertEqual(catalog.categoryIcon(ledgerID: a.id, sourceID: "legacy-shared-source", name: "同名图标", kind: .expense).assetName, "food_5")
        let search = GlobalSearchEngine()
        await search.buildIndexIfNeeded(container: store)
        let hits = await search.search(query: "同名图标", filter: .all).sections.flatMap(\.items)
        XCTAssertEqual(hits.count, 2)
        XCTAssertEqual(hits.first { $0.ledgerName == "合成甲" }?.iconAsset, "food_5")
        XCTAssertEqual(hits.first { $0.ledgerName == "合成乙" }?.iconAsset, "food_30")
    }

    func testReceiptMatcherUsesNewAndLegacyNamesOnlyInTargetLedger() throws {
        let store = try container()
        let context = store.mainContext
        let new = Ledger(name: "新树", currencyCode: "CNY")
        let old = Ledger(name: "旧树", currencyCode: "CNY")
        context.insert(new); context.insert(old)
        LedgerCategorySeeder.seedDefaultCategories(for: new, in: context)
        context.insert(LedgerCategory(sourceIdentifier: "legacy-food", name: "餐饮", kind: .expense,
            systemSymbol: "fork.knife", colorHex: "27C76F", sortOrder: 0, ledger: old))
        try context.save()
        let parsed = ReceiptParser.shared.parse(lines: [
            ParsedReceiptLine(text: "午餐 ¥18.00", boundingBox: CGRect(x: 0.1, y: 0.5, width: 0.5, height: 0.05))
        ])
        XCTAssertEqual(parsed.suggestedCategoryName, "午餐")
        XCTAssertEqual(ReceiptMatcher.match(parsed: parsed, in: context, ledger: new).categoryName, "午餐")
        XCTAssertEqual(ReceiptMatcher.match(parsed: parsed, in: context, ledger: old).categorySourceIdentifier, "legacy-food")
        context.insert(LedgerCategory(sourceIdentifier: "legacy-transport", name: "交通", kind: .expense,
            systemSymbol: "car", colorHex: "27C76F", sortOrder: 1, ledger: old))
        try context.save()
        let parking = ReceiptParser.shared.parse(lines: [
            ParsedReceiptLine(text: "停车缴费 ¥8.00", boundingBox: CGRect(x: 0.1, y: 0.7, width: 0.5, height: 0.05))
        ])
        XCTAssertEqual(parking.suggestedCategoryName, "停车")
        XCTAssertEqual(ReceiptMatcher.match(parsed: parking, in: context, ledger: new).categoryName, "停车")
        XCTAssertEqual(ReceiptMatcher.match(parsed: parking, in: context, ledger: old).categorySourceIdentifier, "legacy-transport")
    }
}
