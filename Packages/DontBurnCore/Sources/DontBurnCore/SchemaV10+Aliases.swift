// The names the rest of the package and the app use for the models of
// version 10, the current one, in a file of their own only for the length of
// SchemaV10.swift.

/// A separate area of work. See ``SchemaV10/Workspace``.
public typealias Workspace = SchemaV10.Workspace
/// A piece of work inside a workspace. See ``SchemaV10/Project``.
public typealias Project = SchemaV10.Project
/// Planned time for one workspace. See ``SchemaV10/TimeBlock``.
public typealias TimeBlock = SchemaV10.TimeBlock
/// One real interval of tracked time. See ``SchemaV10/TimeEntry``.
public typealias TimeEntry = SchemaV10.TimeEntry
/// A rhythm of focus intervals and breaks. See ``SchemaV10/FocusPreset``.
public typealias FocusPreset = SchemaV10.FocusPreset
/// One account in an issue tracker. See ``SchemaV10/TrackerAccount``.
public typealias TrackerAccount = SchemaV10.TrackerAccount
/// A block's or an entry's link to one issue. See ``SchemaV10/IssueLink``.
public typealias IssueLink = SchemaV10.IssueLink
