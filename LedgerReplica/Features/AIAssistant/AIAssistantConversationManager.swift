import Foundation
import Observation

@Observable
@MainActor
final class AIAssistantConversation: Identifiable {
    let id: UUID
    var title: String
    let createdAt: Date
    let session: AIAssistantSession

    init(
        id: UUID = UUID(),
        title: String = "新会话",
        createdAt: Date = Date(),
        session: AIAssistantSession
    ) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.session = session
    }
}

@Observable
@MainActor
final class AIAssistantConversationManager {
    static let shared = AIAssistantConversationManager()

    private(set) var conversations: [AIAssistantConversation] = []
    var activeConversationID: UUID

    init(initialSession: AIAssistantSession? = nil, defaultAccountID: UUID? = nil) {
        let session = initialSession ?? AIAssistantSession(defaultAccountID: defaultAccountID)
        let initial = AIAssistantConversation(session: session)
        self.conversations = [initial]
        self.activeConversationID = initial.id
    }

    var activeConversation: AIAssistantConversation {
        if let match = conversations.first(where: { $0.id == activeConversationID }) {
            return match
        }
        if let first = conversations.first {
            activeConversationID = first.id
            return first
        }
        let fresh = AIAssistantConversation(session: AIAssistantSession())
        conversations = [fresh]
        activeConversationID = fresh.id
        return fresh
    }

    var activeSession: AIAssistantSession {
        activeConversation.session
    }

    @discardableResult
    func createNewConversation(defaultAccountID: UUID? = nil) -> AIAssistantConversation {
        let session = AIAssistantSession(defaultAccountID: defaultAccountID)
        let newConv = AIAssistantConversation(session: session)
        conversations.insert(newConv, at: 0)
        activeConversationID = newConv.id
        return newConv
    }

    func deleteConversation(id: UUID, defaultAccountID: UUID? = nil) {
        guard let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        let isDeletingActive = (activeConversationID == id)
        conversations.remove(at: index)

        if conversations.isEmpty {
            _ = createNewConversation(defaultAccountID: defaultAccountID)
        } else if isDeletingActive {
            let newIndex = min(index, conversations.count - 1)
            activeConversationID = conversations[newIndex].id
        }
    }

    func switchConversation(to id: UUID) {
        if conversations.contains(where: { $0.id == id }) {
            activeConversationID = id
        }
    }

    func updateTitleIfNeeded(for conversationID: UUID, fromUserMessage text: String) {
        guard let conversation = conversations.first(where: { $0.id == conversationID }),
              conversation.title == "新会话" else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let maxLen = 14
        let title = trimmed.count > maxLen ? String(trimmed.prefix(maxLen)) + "…" : trimmed
        conversation.title = title
    }
}
