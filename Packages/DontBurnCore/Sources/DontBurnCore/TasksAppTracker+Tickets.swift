import Foundation

// Which tasks of the Tasks app are a ticket's. The app itself takes time and
// tasks for a ticket to the ticket's task in any project. So this app looks
// for it first, and nothing goes to a project he did not choose.

extension TasksAppTracker {
    /// A task as the app lists it, with its links.
    struct Card: Decodable {
        let id: String
        let title: String
        let project: String?
        let links: [String]?

        /// Its own link to the ticket `target`, see ``TasksApp/target(of:)``, or `nil`.
        func link(to target: String) -> String? {
            links?.first { TasksApp.target(of: $0) == target }
        }
    }

    /// The tasks of the project `scope`, or of all of them, open and closed,
    /// in the order the app goes through them: by the name of each one's file.
    func cards(in scope: String? = nil) async throws -> [Card] {
        let list: CardList = try await connected().call(.list, CardArguments(project: scope))
        return list.tasks.compactMap(\.value).sorted { "\($0.id)." < "\($1.id)." }
    }
}

extension TasksApp {
    /// What `link` names, as the app compares two of them: the key at the end
    /// of a ticket's address in Jira, a card's address in Trello, or any
    /// other address or key itself, without what follows `?` or `#`, and in small letters.
    static func target(of link: String) -> String {
        let link = link.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        guard link.hasPrefix("http://") || link.hasPrefix("https://") else { return link }
        var address = link.prefix { $0 != "?" && $0 != "#" }
        while address.last == "/" {
            address.removeLast()
        }
        if let ticket = address.firstMatch(of: /\/browse\/([a-z][a-z0-9_]*-[0-9]+)$/) {
            return String(ticket.1)
        }
        if let card = address.prefixMatch(of: /https?:\/\/trello\.com\/c\/[a-z0-9_]+/) {
            return String(card.0)
        }
        return String(address)
    }
}

private struct CardArguments: Encodable {
    let project: String?
}

private struct CardList: Decodable {
    let tasks: [Lossy<TasksAppTracker.Card>]
}
