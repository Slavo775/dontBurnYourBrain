// The names the rest of the package and the app use for the models of
// version 9, the current one, in a file of their own only for the length of
// SchemaV9.swift.

/// A separate area of work. See ``SchemaV9/Workspace``.
public typealias Workspace = SchemaV9.Workspace
/// A piece of work inside a workspace. See ``SchemaV9/Project``.
public typealias Project = SchemaV9.Project
/// Planned time for one workspace. See ``SchemaV9/TimeBlock``.
public typealias TimeBlock = SchemaV9.TimeBlock
/// One real interval of tracked time. See ``SchemaV9/TimeEntry``.
public typealias TimeEntry = SchemaV9.TimeEntry
/// A rhythm of focus intervals and breaks. See ``SchemaV9/FocusPreset``.
public typealias FocusPreset = SchemaV9.FocusPreset
/// One account in an issue tracker. See ``SchemaV9/TrackerAccount``.
public typealias TrackerAccount = SchemaV9.TrackerAccount
/// A block's or an entry's link to one issue. See ``SchemaV9/IssueLink``.
public typealias IssueLink = SchemaV9.IssueLink
