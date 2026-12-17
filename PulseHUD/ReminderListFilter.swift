#if os(macOS)
import Foundation

/// A personal reminder list the HUD can draw from.
nonisolated struct ReminderList: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
}

/// Decides which reminder lists feed the HUD.
nonisolated enum ReminderListFilter {
    static let selectedKey = "selected_reminder_list_ids"
    /// Lists that existed when the choice was made, so that newer ones start ticked.
    static let knownKey = "known_reminder_list_ids"

    /// EventKit has no public "is shared" flag, so a shared list with another
    /// name has to be unticked by hand.
    static func isPersonal(title: String, isSubscribed: Bool, isImmutable: Bool, isDelegate: Bool) -> Bool {
        !isSubscribed && !isImmutable && !isDelegate && !title.localizedCaseInsensitiveContains("family")
    }

    /// - Parameter stored: the ticked lists, or nil if the user has never chosen.
    static func selection(personal: [String], stored: [String]?, known: [String]) -> Set<String> {
        guard let stored else { return Set(personal) }
        let added = Set(personal).subtracting(known)
        return Set(personal).intersection(stored).union(added)
    }
}
#endif
