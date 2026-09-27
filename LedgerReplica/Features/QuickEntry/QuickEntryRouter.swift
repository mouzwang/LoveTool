import SwiftUI

@Observable @MainActor
final class QuickEntryRouter {
    static let shared = QuickEntryRouter()

    var showQuickEntry = false

    private init() {}

    func trigger() {
        print("DEBUG_QUICK_ENTRY: trigger() called, setting showQuickEntry to true")
        withAnimation(.spring(response: 0.32, dampingFraction: 0.92)) {
            showQuickEntry = true
        }
    }

    func dismiss() {
        withAnimation(.spring(response: 0.32, dampingFraction: 0.92)) {
            showQuickEntry = false
        }
    }
}
