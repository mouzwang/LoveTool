import Foundation

enum CategoryIconCatalog {
    struct Item: Identifiable {
        let id: String
        let name: String
        let searchTerms: [String]
    }

    struct Group: Identifiable {
        let id: String
        let items: [Item]
    }

    private static let assetsByScene = [
        ("餐饮与买菜", "餐饮 food_5 food_7 food_11 food_14 food_15 food_17 food_20 food_23 food_30 food_41 food_46 food_52 food_54 food_66 food_72 food_89 icon_26 icon_35"),
        ("服饰、美妆与护理", "icon_146 icon_46 护肤 beauty_2 beauty_17 beauty_32 beauty_33 icon_40 icon_55"),
        ("居家、房租与公用费", "住房 icon_97 finance_3 daily_19 daily_5 icon_59 daily_13 daily_20 icon_64 daily_79 维修 custom_materials"),
        ("购物与日用品", "shop_3 icon_121 daily_35 daily_23 daily_32 icon_45"),
        ("交通与旅行", "car_1 icon_80 icon_83 icon_84 icon_85 icon_86 icon_151 icon_155 icon_82 travel_4 icon_94 icon_95 icon_96 travel_2 度假 custom_ferry custom_license custom_fuel custom_car_care custom_parking"),
        ("数码、通讯与办公", "digital_1 digital_6 icon_71 icon_91 通讯 work_7 work_15 daily_14 work_12 digital_12"),
        ("娱乐、运动与积分", "icon_115 game_2 game_5 game_6 game_8 game_16 icon_98 icon_99 icon_154 custom_drama custom_mic custom_hotspring"),
        ("医疗、健康与保险", "health_1 health_3 health_7 health_9 health_12 health_15 icon_112 icon_113 finance_16"),
        ("学习与教育", "icon_76 书籍 教育"),
        ("家庭、萌宠、社交与礼物", "家人 icon_124 icon_144 社交 icon_127 icon_130 icon_126 icon_22 icon_36 icon_131 礼物 icon_18 icon_10 icon_138 礼金 红包 icon_19 捐赠 custom_funeral"),
        ("婚庆与纪念", "icon_129 icon_54 icon_41 icon_72 icon_134"),
        ("工资、奖金与副业", "工资 奖金 兼职 福利 icon_13 icon_14 icon_78 shop_2 custom_overtime"),
        ("财务、意外与通用", "投资 退款 彩票 icon_120 icon_12 icon_2 icon_3 icon_5 icon_6 icon_7 finance_1 finance_2 finance_7 finance_9 finance_10 finance_12 finance_13 finance_19 import_income_default_icon import_outcome_default_icon custom_lost custom_bad_debt")
    ]

    // Alternate keys remain loadable and contribute their search terms.
    private static let duplicateKeys: [String: String] = [
        "icon_12": "彩票", "icon_120": "彩票",
        "icon_10": "礼金", "icon_138": "礼金",
        "icon_54": "icon_129", "icon_96": "travel_2", "icon_76": "书籍",
        "icon_19": "捐赠", "icon_131": "礼物", "通讯": "icon_91"
    ]

    private static let searchAliases: [String: [String]] = [
        "icon_151": ["公交", "公车", "巴士"],
        "icon_82": ["飞机", "机票"], "travel_4": ["机票", "飞机", "航空"],
        "红包": ["红包", "利是"], "礼金": ["礼金", "红包", "份子钱"],
        "food_17": ["鸡腿"], "food_54": ["餐具", "刀叉", "三餐", "早午晚餐", "一日三餐"],
        "food_41": ["水果", "苹果"], "food_52": ["零食", "爆米花"],
        "icon_99": ["运动", "篮球"], "icon_98": ["运动", "羽毛球"],
        "import_income_default_icon": ["通用收入"], "import_outcome_default_icon": ["通用支出"],
        "custom_drama": ["话剧", "戏剧", "剧场", "面具"],
        "custom_mic": ["K歌", "K 歌", "KTV", "卡拉OK", "麦克风", "演唱会"],
        "custom_hotspring": ["温泉洗浴", "泡汤", "澡堂", "浴缸"],
        "custom_funeral": ["白事", "白事收礼", "丧礼", "奠仪", "菊花"],
        "custom_ferry": ["船票", "轮渡", "客船", "渡轮"],
        "custom_license": ["驾照", "驾驶证", "驾驶执照"],
        "custom_fuel": ["加油", "油费", "加油站", "油枪"],
        "custom_lost": ["意外丢失", "失物", "遗失"],
        "custom_materials": ["装修材料", "木板", "建材"],
        "custom_car_care": ["保养", "车辆保养", "养车", "机油"],
        "custom_parking": ["停车", "停车费", "车位"],
        "custom_bad_debt": ["烂账损失", "坏账", "坏账损失"],
        "custom_overtime": ["加班收入", "加班费", "加班"]
    ]

    static let keys = Set(assetsByScene.flatMap { $0.1.split(separator: " ").map(String.init) })

    static func canonicalKey(for key: String) -> String {
        duplicateKeys[key] ?? key
    }

    static let groups: [Group] = {
        var names = CategorySymbolResolver.assetNamesForSearch
        for group in LedgerCategorySeeder.groups {
            names[group.asset, default: []].append(group.name)
            for child in group.children { names[child.asset, default: []].append(child.name) }
        }
        for (key, aliases) in searchAliases { names[key, default: []].append(contentsOf: aliases) }
        for (alias, canonical) in duplicateKeys {
            names[canonical, default: []].append(contentsOf: (names[alias] ?? []) + [alias])
        }
        return assetsByScene.map { scene, keys in
            Group(id: scene, items: keys.split(separator: " ").map(String.init).filter { duplicateKeys[$0] == nil }.map { key in
                let terms = names[key] ?? []
                return Item(id: key, name: searchAliases[key]?.first ?? terms.first ?? scene,
                            searchTerms: Array(Set(terms + [scene, key, terms.first ?? scene])))
            })
        }
    }()

    private static let names = Dictionary(uniqueKeysWithValues: groups.flatMap(\.items).map { ($0.id, $0.name) })

    static func name(for key: String) -> String? {
        names[canonicalKey(for: key)]
    }

    static func results(for query: String) -> [Item] {
        let term = CategorySymbolResolver.clean(query)
        let items = groups.flatMap(\.items)
        guard !term.isEmpty else { return items }
        return items.filter { item in item.searchTerms.contains { $0.localizedStandardContains(term) } }
    }
}
