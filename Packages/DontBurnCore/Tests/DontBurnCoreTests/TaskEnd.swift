/// What `task` ends with, or nil when the test is cancelled first, such as by
/// its time limit. Awaiting `task` itself ignores that cancellation, so a task
/// that never ended, such as a send a fake holds, would hang the test instead
/// of failing it. A caller that needs the end writes
/// `try #require(await end(of: task), "<what never ended>").get()`.
func end<Success, Failure>(of task: Task<Success, Failure>) async -> Result<Success, Failure>? {
    let (ends, ending) = AsyncStream<Result<Success, Failure>>.makeStream()
    // Apart from the test's task, so a cancelled test stops waiting even when the task never ends.
    Task { await ending.yield(task.result) }
    for await end in ends {
        return end
    }
    return nil
}
