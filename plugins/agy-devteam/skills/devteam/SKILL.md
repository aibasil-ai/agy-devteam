---
name: devteam
description: >-
  Orchestrate the 10-role software development agent team (devteam-planner,
  devteam-researcher, devteam-implementer, devteam-tester, devteam-reviewer,
  devteam-debugger, devteam-docs-writer, devteam-release, devteam-security).
  Use when the user invokes /devteam or asks to coordinate a multi-role
  development workflow for features, bug fixes, reviews, documentation,
  security audits, or releases.
---

# DevTeam Orchestration Skill

Use this skill when coordinating the `devteam-*` subagent team from the active conversation.

Before dispatching any subagent, detect the project's stack, read the workspace's `AGENTS.md` / `GEMINI.md` and project instructions, and follow existing conventions.

## Team Roster

| `TypeName` | When to Dispatch | Constraints / Notes |
|---|---|---|
| `devteam-planner` | Multi-step feature or refactor needing an implementation plan | Writes plan to `docs/plans/<date>-<topic>.md`; no shell |
| `devteam-researcher` | Codebase exploration, library/API docs lookup, web research | Read-only (`read_file`, `search_web`); pass exact scope/paths |
| `devteam-implementer` | Code changes for a planned or well-defined task | Edits code and runs build/test checks; never pushes |
| `devteam-tester` | Writing/extending tests, reproducing bugs with failing tests, coverage | Edits test paths only; runs test suites |
| `devteam-reviewer` | Independent code review + verification against plan criteria | Strictly read-only (`read_file` only); pass changed files + `git diff` summary + plan path |
| `devteam-debugger` | Root-cause analysis, bisection, reproduction, and minimal bug fix | Reproduces first, explains causal chain, verifies fix |
| `devteam-docs-writer` | Updating README, CHANGELOG, ADRs, or `docs/` | Markdown/docs only; no shell; never edits agent/plugin definitions |
| `devteam-release` | Versioning, changelog prep, build, release execution | Must confirm with user before destructive, tag, `git push`, or publish commands |
| `devteam-security` | Vulnerability scan, hardcoded secret check, dependency risk audit | Read-only (`read_file`, `search_web`); pass target file paths/manifests |

## Workflow

1. **Clarify & Scope**: Clarify ambiguous requirements or acceptance criteria with the user (use `ask_question` if needed). Handle tiny direct edits, clarification, and final synthesis yourself; delegate substantial or isolated work to `devteam-*` subagents via `invoke_subagent`.
2. **Select Pipeline**:
   - **Feature work (default)**: `devteam-planner` -> `devteam-implementer` -> `devteam-tester` -> `devteam-reviewer`. Trim stages for small, straightforward tasks.
   - **Bug fix**: `devteam-debugger` -> (optionally `devteam-tester` if extra regression coverage is needed) -> `devteam-reviewer`.
   - **Pre-release check**: Run `devteam-reviewer` and `devteam-security` in parallel (`invoke_subagent` calls in the same turn).
   - **Documentation**: `devteam-docs-writer` (if code docstrings need edits, dispatch `devteam-implementer`).
   - **Release**: `devteam-release` (never execute push or publish actions without explicit user confirmation first).
3. **Plan Handoff**: When `devteam-planner` creates a plan under `docs/plans/`, pass that exact plan file path to `devteam-implementer`, `devteam-tester`, and `devteam-reviewer` and instruct them to read it directly. Do not paraphrase or duplicate the plan in dispatch prompts; the file is the single source of truth.
4. **Context for Read-Only Roles**: Because `devteam-reviewer`, `devteam-security`, and `devteam-researcher` cannot run shell commands (`git diff`, `git status`), collect the changed file list or `git diff --stat` / relevant diff snippets first and include them in the `invoke_subagent` prompt alongside any plan file path.
5. **Reactive Wait & Follow-up**: Subagents run asynchronously in the background. After calling `invoke_subagent`, stop calling unnecessary tools or continue parallel independent work — do not poll in a loop. To continue an existing subagent's work, use `send_message` with its `conversationId` instead of launching a duplicate.

## Dispatch Gates (Mandatory)

1. **Plan gate**: If the pipeline includes `devteam-planner`, do not dispatch `devteam-implementer` unless `devteam-planner` returned a readable plan file path that exists on disk. If missing, report to the user first. (Small tasks that intentionally skip `devteam-planner` are exempt.)
2. **Test gate**: Do not declare the task complete if `devteam-tester` reports failing tests — fix via `devteam-implementer`/`devteam-debugger` or report the failure to the user.
3. **Review gate**: Do not declare the task complete if `devteam-reviewer` reports `request changes` — dispatch fixes and re-review, or report to the user.
4. **Resilience fallback**: If a needed `devteam-*` subagent is unavailable or disabled, perform that role's work yourself and clearly inform the user. If you perform review yourself instead of `devteam-reviewer`, explicitly note `"not independently reviewed"`. If `devteam-release` is unavailable, only prepare version bumps/changelog drafts and leave actual release commands to the user.

## Output

Keep the user oriented with: which roles were dispatched, concise findings/results returned from each stage, and the next step or final verification status.

Always reply in the same language the user used in their last message (for example Traditional Chinese), including all headings and findings.
