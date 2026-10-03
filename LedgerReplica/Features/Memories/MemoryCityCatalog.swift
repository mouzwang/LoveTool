import Foundation

/// Offline city coordinates, used when Apple's regional search cannot resolve overseas cities.
actor MemoryCityCatalog {
    static let shared = MemoryCityCatalog()
    private struct City: Decodable {
        let name: String
        let aliases: [String]
        let countryCode: String
        let province: String
        let latitude: Double
        let longitude: Double
        let population: Int
    }
    private var cities: [City]?
    private let locale = Locale(identifier: "zh_Hans_CN")
    private static func normalized(_ value: String) -> String {
        value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(String.init).joined()
    }
    private func load() -> Bool {
        if cities == nil {
            guard let url = Bundle.main.url(forResource: "cities", withExtension: "json"),
                  let data = try? Data(contentsOf: url), let decoded = try? JSONDecoder().decode([City].self, from: data) else { return false }
            cities = decoded
        }
        return true
    }
    /// Alternate-language names must identify the same city, not merely a nearby coordinate.
    func identity(for place: MemoryPlace) -> String? {
        guard load() else { return nil }
        func alias(_ name: String) -> String {
            var value = Self.normalized(name)
            if place.countryCode == "CN", value.hasSuffix("市") { value.removeLast() }
            return value
        }
        let name = alias(place.name)
        let city = cities?.filter {
            $0.countryCode == place.countryCode && abs($0.latitude - place.latitude) < 0.3 && abs($0.longitude - place.longitude) < 0.4 && $0.aliases.contains { alias($0) == name }
        }.min { lhs, rhs in
            hypot(lhs.latitude - place.latitude, lhs.longitude - place.longitude) < hypot(rhs.latitude - place.latitude, rhs.longitude - place.longitude)
        }
        return city.map { "\($0.countryCode)|\($0.latitude)|\($0.longitude)" }
    }
    func search(_ query: String) -> [MemoryPlace] {
        guard load() else { return [] }
        var term = Self.normalized(query)
        guard term.count >= 2 else { return [] }
        let countries = Locale.Region.isoRegions.map(\.identifier).flatMap { code -> [(String, String)] in
            [locale.localizedString(forRegionCode: code), Locale(identifier: "en_US").localizedString(forRegionCode: code)]
                .compactMap { $0 }.map { (Self.normalized($0), code) }
        }.sorted { $0.0.count > $1.0.count }
        let explicitCountry = countries.first { !$0.0.isEmpty && term.contains($0.0) }
        if let explicitCountry { term = term.replacingOccurrences(of: explicitCountry.0, with: "") }
        guard term.count >= 2 else { return [] }
        let matches = (cities ?? []).compactMap { city -> (City, Bool)? in
            guard explicitCountry == nil || city.countryCode == explicitCountry?.1 else { return nil }
            let aliases = city.aliases.map(Self.normalized)
            if aliases.contains(term) { return (city, true) }
            if term.count >= 3 && aliases.contains(where: { $0.hasPrefix(term) }) { return (city, false) }
            return nil
        }.sorted { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 }
            return lhs.0.population > rhs.0.population
        }
        return matches.prefix(20).map { city, _ in
            MemoryPlace(id: MemoryPlace.key(countryCode: city.countryCode, province: city.province, city: city.name),
                        country: locale.localizedString(forRegionCode: city.countryCode) ?? city.countryCode,
                        countryCode: city.countryCode, province: city.province, name: city.name,
                        latitude: city.latitude, longitude: city.longitude)
        }
    }
}
