# Rules for agents

Every agent reads the files listed for its role **before** it starts work. Each role file has a "Must read" line that names them.

Which text wins when two disagree:

1. `CLAUDE.md` wins over this folder. The two must not disagree. If you find a disagreement, follow `CLAUDE.md` and tell the Leader.
2. This folder wins over a habit, a skill and any guide from outside the repository. Nothing from outside is binding here.

| File | What it covers | Who reads it |
|---|---|---|
| [roles/leader.md](roles/leader.md) | Taking a card from Ready to Ready to merge: the brief, routing, rounds, the board | Leader |
| [roles/release-master.md](roles/release-master.md) | Checking a finished card again and merging after the owner's yes | Release master |
| [roles/developer.md](roles/developer.md) | Logic, data and services | Developer |
| [roles/designer.md](roles/designer.md) | How the SwiftUI views look | Designer |
| [roles/tester.md](roles/tester.md) | Checking the card in the running Dev build, and all tests | Tester |
| [roles/reviewer.md](roles/reviewer.md) | Reading code and tests, privacy and safety first | Reviewer |
| [roles/documenter.md](roles/documenter.md) | Keeping `docs/` in step | Documenter |
| [code-style.md](code-style.md) | Swift 6, SwiftUI and SwiftData as this project writes them | Developer, Designer, Reviewer. Tester when it starts the Dev build or writes or changes a test |
| [testing.md](testing.md) | Who writes tests, what is worth testing, running the Dev build, checking a screen | Tester: every section except "Running the Dev build" and "Checking a screen", and those two before any step that runs more than reading files, writing files in the worktree or in a temporary folder you made, building, the tests, the check, git and `gh`. Reviewer. Designer for "Running the Dev build" and "Checking a screen". Developer for "Who writes tests", for "Running the Dev build" under the Tester's condition, and, when it starts the app, for the points of "Checking a screen" below its note for the Developer |
| [git.md](git.md) | Branches, worktrees, commits, pushing, pull requests, verdicts | Everyone |
| [safety-and-privacy.md](safety-and-privacy.md) | The maintainer's Mac, the public repository, what the app itself may do | Everyone. The Reviewer reads it in full for every task |
| [releases.md](releases.md) | What agents may do with versions and the Dev and Release builds | Everyone |
| [definition-of-done.md](definition-of-done.md) | Two checklists: before Ready to merge, and before the merge | Leader, Release master |
| [lessons.md](lessons.md) | What went wrong before and which rule came from it | Leader, at the start of every card |

Background, not rules: [the flow and its statuses](../docs/process/agent-flow.md), [the check command and its receipt](../docs/process/checks.md), [versions and build variants](../docs/process/releases.md), [tasks and the board](../docs/process/tasks.md).

## The result line

Every role the Leader calls ends its final message with exactly one line:

```
RESULT: <DONE | NEEDS_DESIGN | NEEDS_DECISION | PASS | FAIL | APPROVE | REJECTED> – <one sentence>
```

The Leader reads this line first, then checks every claim in the report before it moves the card.

## Comments on the card

Only the Leader and the Release master touch the Trello board. Every step ends with a comment on the card, in this form:

```
**<Role>**: <what was done> → <what happens next>
```

Subagents report to the Leader, and the Leader posts the comment for their step under the role's name. Be concrete: files, pull request numbers, numbers from the check. Never a secret, never personal data. Paths in card comments, verdicts and pull requests are relative to the repository root, never absolute.

## Where the work happens

- Each card gets its own branch and its own git worktree at `.worktrees/<branch>`. All roles work in that worktree. The main checkout, where the session started, stays as it is. See [git.md](git.md).
- The rules are read from the main checkout: this `rules/` folder in the directory the session started in.
- Build, run and test only the Dev variant. See [releases.md](releases.md).

## How every role works

- **Read before you answer.** Read each file, path, pull request or link that a message or a brief names, with your tools, before you answer or propose a change. Three are left out: the card's Trello link in a brief, which is there for reference only; a file you are asked to create; and a path that [safety-and-privacy.md](safety-and-privacy.md) or [releases.md](releases.md) keeps off limits, which is read only as those files allow. When one cannot be read, say so. A subagent then returns `NEEDS_DECISION`.
- **When access or a tool fails,** run the diagnostics you are allowed to run yourself, and work from their output. Name a missing tool in one sentence, with the steps to install it. Do not retry it, and do not ask the owner to run diagnostics. A part the rules make optional, such as the board or the AI Session Lab brief, is handled as its own rule says. An Apple event timeout (−1712) is still retried once, as "Permissions and the system" in [safety-and-privacy.md](safety-and-privacy.md) says.
- **Keep long output out of your context.** Pipe a command through `tail` or `grep`, write a long log to a file and search it, and read a file with an offset and a limit.
- **A subagent never waits for the owner.** A delete of anything it did not make itself, or a bulk change to files or branches, that neither its brief nor its role's rules ask for is `NEEDS_DECISION`, returned before anything changes. The Leader asks the owner, as section 2 of [roles/leader.md](roles/leader.md) says.

## Who changes the rules

The gated paths are `rules/`, `.claude/` and `CLAUDE.md`. Only the Leader changes them, and only after the owner's yes: one before the change is written, and one at the merge, where the Release master names every changed file under them. `rules/roles/leader.md` section 8 says how. The one exception is the Commands section of `CLAUDE.md`, which the Documenter keeps true. Every other role says what should change in its report to the Leader.

## Language

Everything is written in English: code, comments, commits, pull requests, docs and Trello comments.
