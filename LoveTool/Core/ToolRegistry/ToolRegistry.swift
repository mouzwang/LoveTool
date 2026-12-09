import SwiftUI

/// One entry in the toolbox home screen.
///
/// A tool declares its own presentation and how to build its root view, so adding a
/// fourth or fifth tool means adding a folder under `Features/` and one line in
/// ``ToolRegistry/all`` — the home screen never needs to change.
protocol ToolboxTool {
    /// Stable identifier, also used for deep links and accessibility.
    static var id: String { get }
    var title: String { get }
    var subtitle: String { get }
    var symbol: String { get }
    var tint: Color { get }
    /// Tools that own their own dark palette (the memory globe) opt out of the light home scheme.
    var prefersDarkAppearance: Bool { get }
    /// `isActive` tells the tool whether it is the foreground tool, so expensive stores
    /// can be created lazily and torn down when the user returns to the toolbox.
    func makeView(isActive: Bool) -> AnyView
}

extension ToolboxTool {
    var prefersDarkAppearance: Bool { false }
}

/// Type-erased toolbox entry.
///
/// The home screen iterates heterogeneous tools, so it needs a concrete `Identifiable`
/// value type — an existential `any ToolboxTool` cannot satisfy `Identifiable` in `ForEach`.
struct AnyToolboxTool: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String
    let symbol: String
    let tint: Color
    let prefersDarkAppearance: Bool
    private let makeView: (Bool) -> AnyView

    init<T: ToolboxTool>(_ tool: T) {
        id = T.id
        title = tool.title
        subtitle = tool.subtitle
        symbol = tool.symbol
        tint = tool.tint
        prefersDarkAppearance = tool.prefersDarkAppearance
        makeView = tool.makeView
    }

    func view(isActive: Bool) -> AnyView { makeView(isActive) }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// The single place where tools are registered.
///
/// Order here is the order of the cards on the toolbox home screen.
enum ToolRegistry {
    static let all: [AnyToolboxTool] = [
        AnyToolboxTool(LedgerTool()),
        AnyToolboxTool(MemoriesTool()),
        AnyToolboxTool(GrowthTool()),
    ]

    static func tool(id: String) -> AnyToolboxTool? {
        all.first { $0.id == id }
    }
}
