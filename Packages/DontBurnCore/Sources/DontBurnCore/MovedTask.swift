import Foundation

/// An own task on its way to a tracker that takes tasks with their past, see
/// ``TrackerCapability/takeTasks``.
public struct MovedTask: Equatable, Sendable {
    /// A day with time on it, and whose time that is.
    public struct Day: Hashable, Sendable {
        /// The day, such as `2026-12-26`.
        public let name: String
        /// Whether it is agents' time, and not the owner's.
        public let isAgents: Bool
    }

    /// Its own identifier, by which the tracker knows it again.
    public let id: UUID
    /// What it is.
    public let title: String
    /// What it refers to, such as a ticket's key or an `https` address, or empty.
    public let reference: String
    /// Its note, of one or more lines, or empty.
    public let note: String
    /// Whether it is done.
    public let isDone: Bool
    /// The days it was worked on. None for one with no time.
    public let days: Set<Day>
    /// The key of the issue it became when it was moved before, or `nil`.
    public var earlier: String?
    /// The keys of the issues that took its time before it moved, see
    /// ``TimeCopy``, the one of its latest day first.
    public var holders: [String] = []

    /// The first and the last day it was worked on, such as `2026-12-26`, or
    /// `nil` for one with no time.
    var worked: ClosedRange<String>? {
        let names = days.map(\.name)
        return names.min().flatMap { first in names.max().map { first ... $0 } }
    }
}

/// The issue of a tracker that an own task is, or becomes, and the time it holds there.
public struct TaskPlace: Equatable, Sendable {
    /// Whose the issue is there.
    public enum Owner: Sendable {
        /// The own task's: it was taken there before.
        case task
        /// Another own task's, or another app's.
        case another
        /// Nobody's yet, as one that came with a file of hours.
        case nobody
    }

    /// One stretch of time on it.
    public struct Stretch: Equatable, Sendable {
        /// Its identifier, as a worklog's.
        public let id: String
        /// The day it is on, such as `2026-12-26`.
        public let day: String
        /// Its length, in seconds.
        public let seconds: Int
        /// Whether it is agents' time, and not the owner's.
        public let isAgents: Bool
    }

    /// The issue.
    public let issue: Issue
    /// Whose it is.
    public var owner = Owner.task
    /// The scope it is in, where that is known.
    public var scope: String?
    /// Whether nothing but its title says that it may be the own task's.
    public var isByTitle = false
    /// Its time.
    public var time: [Stretch]
}
