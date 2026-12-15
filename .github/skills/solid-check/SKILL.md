---
name: solid-check
description: Reviews the developer's changes (committed, uncommitted and untracked, compared with upstream/master) for SOLID principle violations, helps fix them, and when no blocking finding remains offers to sign the code for a "[skill]" pull request. Use when the user asks for a SOLID check, a design review before a PR, or to sign the skill check.
---

# SOLID check

Review ONLY the developer's changes against the five SOLID principles. When there are no
blocking findings, offer to sign this exact version of the code.

## 1. Find the changes

Run these from the repository root:

```bash
git fetch upstream master                       # best effort; continue if offline
git diff --name-only upstream/master            # committed + staged + unstaged changes
git ls-files --others --exclude-standard        # untracked, non-ignored files
```

- Union of both lists = the files to review. Ignore deleted files and non-code files
  (docs, lockfiles, images, generated files).
- Use `git diff upstream/master -- <file>` to see exactly which lines changed; untracked
  files are entirely new.
- If the `upstream` remote does not exist, tell the developer to add it
  (`git remote add upstream <url-of-the-main-repo>`) and stop.
- Review only the changed lines and the code they directly touch. Do not report problems in
  untouched code.

## 2. Review against the five principles

| | Principle | Look for |
|---|---|---|
| **S** | Single Responsibility | Classes or functions doing more than one job (e.g. parsing + validation + persistence + formatting together). |
| **O** | Open/Closed | New behavior added by editing a switch / if-elif chain instead of extending (new subclass, strategy, registry entry). |
| **L** | Liskov Substitution | Subclasses that break the parent's contract: raising on inherited methods (`NotImplementedError`, no-op overrides), narrowing accepted inputs, changing expected behavior or return types. |
| **I** | Interface Segregation | Fat interfaces / abstract classes forcing implementers to stub methods they do not use. |
| **D** | Dependency Inversion | High-level code instantiating concrete dependencies directly (DB clients, HTTP clients, file systems) instead of receiving abstractions. |

Severity:
- **blocking**: a clear violation that makes the new code hard to extend, test or substitute.
- **advice**: a smell or a borderline case; worth mentioning, does not stop signing.

When unsure, choose **advice**, not blocking.

## 3. Report

One entry per finding, most severe first:

```
file:line | Principle | blocking|advice
  Why: <short explanation>
  Fix: <suggested fix>
```

End with a summary: number of blocking findings and number of advice findings.
If there are no findings at all, say so.

## 4. Fixing

If the developer asks, help fix the findings (small, focused edits), then run the whole check
again from step 1. Repeat until there are no blocking findings or the developer stops.

## 5. Signing

The check passes only when there are **no blocking findings**. Then, and only then, ask exactly:

> ✅ SOLID check passed. Sign this version for the PR? [y/N]

- **Yes**: run `scripts/skill-check/sign.sh` and show its complete output. If it fails, show
  the error and stop (do not retry in a loop). On success remind the developer to commit
  immediately with `git add -A && git commit`, without editing any file first.
- **No** (or anything else): stop. The developer can keep coding and re-run the skill later.

## Hard rules

- NEVER offer signing while any blocking finding exists.
- NEVER edit, create, move or delete any file after signing: it would invalidate the signature.
- NEVER run `sign.sh` without an explicit "yes" to the question above.
- NEVER commit on the developer's behalf unless they explicitly ask.
