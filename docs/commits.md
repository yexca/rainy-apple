# Commits and Merges

## Commit Format

```text
<type>(<scope>): <description>
```

| Type | For |
| --- | --- |
| `feat`, `fix`, `perf` | A change in behavior: new, corrected, or faster |
| `refactor` | Code that behaves as before |
| `docs`, `test`, `ci` | Only documentation, tests, or workflows |
| `chore` | Build settings, release preparation, and other upkeep |
| `revert` | Undoing an earlier commit |
| `merge` | A merge commit, and only that |

The scope is required. It names the part in lower case: `app`, a module such as
`player`, `audio`, `api`, or `screens`, `kit` for several modules, or `agents`
for the agent guide. The description says what the commit does; the body says
why.

```text
feat(player): add sleep timer
fix(audio): keep the position when an output goes away
docs(agents): name the checks that need a Mac
```

## Signing

Commits are signed. When the signer is locked or missing, the commit waits for
the maintainer: signing is neither turned off nor given another key.

## Merging Into Main

A branch reaches `main` as one squash commit, or through a merge commit when its
history is worth keeping. The branch is judged as a whole:

- **Keep the history** when every commit is a step of its own that passes the
  [checks](testing.md) alone, and the steps are worth reading, reverting, or
  bisecting apart, such as a refactoring and then the behavior that needs it.
  Use `git merge --no-ff`, with the subject
  `merge(<scope>): integrate <summary>`.
- **Squash** everything else: a single commit, one logical change, or commits
  that record how the work went, such as work in progress, review fixes, and
  reverts of the branch's own attempts. Use `git merge --squash`; the one commit
  describes the whole change and sums up its parts in the body.

Merges from `main` into the branch are no reason to keep its history. When only
some commits are steps of their own and the rest cannot be folded into them,
squash.

Before either merge, bring the branch up to date with `main` and run the checks
for what it changes. A squashed branch is not an ancestor of `main`: make sure
that `git diff main <branch>` is empty before deleting it. On GitHub, the title
of a squash or merge commit follows the same format.
