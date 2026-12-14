## Overview

Agents produce amazing prototypes.
An SDLC process is designed to produce quality production code.
This repo provides skills to structure agent workflows and produce high quality code.

This is achieved by:
* outlining a workflow that emphasizes specing, planning, testing, verification, and architecture/design
* agent reviews at every stage

The downside is increased time and cost for AI to implement a change.

For a sustained non-prototype code base you should save on time and costs due to
* Fewer defects
* A more agile code base (future changes are less costly to make)
* You spend less time reviewing and testing agent code


## Workflow

The Overall flow:

Find work -> Spec with a grilling session -> create Tickets -> Implement a ticket

Workflows are started by you, normally with a frontier model using these skills:

* [/grill-with-docs](./vendor/mattpocock/skills/engineering/grill-with-docs/SKILL.md) - new feature or enhancement
* [/improve-codebase-architecture](./vendor/mattpocock/skills/engineering/improve-codebase-architecture/SKILL.md) - cleanup your slop, goes into a grilling session
* [/diagnosing-bugs](./vendor/mattpocock/skills/engineering/diagnosing-bugs/SKILL.md)
* [/easy-issues](./skills/easy-issues/SKILL.md) - clear straightforward tracker tasks autonomously, simplest first

Next work can then be broken down into slices and published with:

* [/tickets](./skills/tickets/SKILL.md) ([/github-tickets](./skills/github-tickets/SKILL.md) for Github users)

The process of slicing up work into separate tickets strictly speaking isn't necessary.
However, the right size work items will keep context sizes from bloating to help agents perform better.

Then implement changes with

* [/implement](./skills/implement/SKILL.md)
* [/implement-simple](./skills/implement-simple/SKILL.md) - no planning phase

This orcestrates planning, implementing, reviewing, and verification.
If you install the agents in this repo, it will use them to switch between different models for planning (expensive) and implementation (cheaper).

If you didn't use these flows and an agent already wrote code, you can use
* [/code-review-with-followup](./skills/code-review-with-followup/SKILL.md) - a reviewer reviews and then checks on review fixes by a coder
* [/verify](./skills/verify/SKILL.md) - throrough testing of changes
* [/wrap-up](./skills/wrap-up/SKILL.md) - commit and send a /pull-request
* [/cleanup](./skills/cleanup/SKILL.md) - after the merge: drop the branch, worktree, temp files, containers, and images

## Customizing

The skill files are designed to be generic with respect to programming language and project.
You customize things for your repo by editing
* AGENTS.md (or CLAUDE.md)
* CODING_STANDARDS.md - for writing and reviewing code, this project has a generator

If you make changes to the skills themselves, see [CONTRIBUTING.md](./CONTRIBUTING.md) for how to test changes to this repo.


### Installing

Clone with the pinned Matt Pocock and ste-writing submodules, then install this
repository's local overrides and referenced vendored dependencies:

```sh
git clone --recurse-submodules https://github.com/gregwebs/skills-sdlc.git
cd skills-sdlc
./scripts/install-skills.sh
```

For an existing checkout, initialize the recorded submodules before installing:

```sh
git submodule update --init --recursive
./scripts/install-skills.sh
```

The installer links local overrides and only the vendored skills referenced by
this repository. Links target this checkout; after pulling the superproject,
update initialized submodules to their recorded gitlinks before reinstalling if
necessary. A plain pull can leave the upstream checkout old or missing.

When `~/.claude` exists, matching links are also installed in `~/.claude/skills`.

Generate a project's `CODING_STANDARDS.md` from this repository's
[standards/](./standards) documents with:

```sh
./scripts/install-standards.sh [--help] [--list] [--force] [standard...]
# example
./scripts/install-standards.sh bash coding go security > CODING_STANDARDS.md
```

Positional arguments name which `standards/*.md` documents to add to the standard and in which order.

You may not always go through the full flow. Sometimes the bug seems very simple and you can just ask the agent to fix it and then send a [/pull-request](./skills/pull-request/SKILL.md). Or you think a grilling session is unnecessary for a simple change and you go from a conversation to [/tickets](./skills/tickets/SKILL.md). The workflow has lots of pieces that you can use however you see fit.

Install the repository's agent definitions for the platforms you use:

```sh
./scripts/install-agents.sh [--platform claude|codex|antigravity|all]... [--dry-run] [--force] [--help]
```

Each agent is three files in [agents/](./agents):

* `<name>.cue` - the source definition, with one block per platform holding
  that platform's own fields
* `<name>.json` - generated from the CUE and checked in, so installing needs no
  CUE toolchain
* `<name>.md` - the system prompt

The installer renders those into `~/.claude/agents/<name>.md`,
`~/.codex/agents/<name>.toml`, and `~/.gemini/config/agents/<name>.md`, and adds
that directory to `~/.gemini/config/agents.json` because Antigravity only finds
custom agents through that manifest. The manifest is merged: other entries and
keys are kept, and an entry already naming the directory is left alone. Without
`--platform` it installs every platform whose configuration directory exists.
Destination directories are created as needed, unchanged files are left alone,
and a differing file is refused unless you pass `--force`, which keeps a
timestamped backup beside it. You can edit the checked-in JSON or markdown in
place; regenerate the JSON from CUE with:

```sh
./scripts/generate-agents-json.sh [--check]
```

The shipped Antigravity definitions use the `pro` model tier for `planner` and
`flash` for `implementer`. Those tiers (plus `inherit`) are the only values
Antigravity accepts in a custom agent, and which model each resolves to comes
from your Antigravity configuration, so the same definitions work on any plan.

`--check` reports stale JSON without writing, and CI enforces it. See
[ADR 0002](./docs/adr/0002-agents-from-one-cue-source.md) for why. Pi subagents
are not installed: its frontmatter differs between subagent plugins.

The best setup requires using multiple AI providers and that will require making additional subagent definitions.
I also have a [Pi plugin for dynamically altering the subagents based on available quota](https://github.com/gregwebs/pi-quota-dispatcher).

This only installs a few default subagents, but you can customize the skills by setting up these agents:
* coder, verifier, tester - falls back to implementer
* reviewer, reviewer-simple, plan-reviewer - falls back to implementer


### Differences

The main difference between this repo and using mattpocock/skills directly is
* an implementation plan
* reviews at every step
* [/verify](./skills/verify/SKILL.md) instead of [/tdd](./vendor/mattpocock/skills/engineering/tdd/SKILL.md)

#### Implement with a plan

The override of [/implement](./skills/implement/SKILL.md) adds the concept of an Implementation Plan. The spec created by mattpocock/skills is intentionally not very detailed since details can change.
An Implementation Plan is detailed, and is generated at the start of the implementation. This can be done in plan mode by a smarter agent (Opus/Fable).
After the plan is approved a more efficient agent (Sonnet) can take over.

### Verifications

[/verify](./skills/verify/SKILL.md) replaces [/tdd](./vendor/mattpocock/skills/engineering/tdd/SKILL.md)

[/verify](./skills/verify/SKILL.md) focuses on test quality rather than quantity.
Testing has great evidence behind it in human software engineering.
However, without proper guidance on how to test, the LLM [tests do not necesssarily equate to better code](https://arxiv.org/abs/2602.07900).

### Model selection

An `implementer` agent is included that actually writes the code.
This agent uses Sonnet (with Claude).
A `planner` agent uses Opus.

If you have a very simple task that you want to oversee, you can just use /plan.
In claude, With permission `defaultMode` is separately set to `plan` and 
the `opusplan` model alias- this can be done in  `.claude/settings.local.json`.
This requires explicit approval to move between planning and implementation.
Opus Plan mode helps ensure cost effective module usage by switching between Opus for planning and Sonnet for implementation.

The workflow in this repo does an automatic planning mode (no user approval required)- this works if you already aligned with the [/grill-with-docs](./vendor/mattpocock/skills/engineering/grill-with-docs/SKILL.md).


#### Agent review at every step

A separate agent provides an adversarial review of both the plan and the code.

#### Agent sends a Pull Request

A [/pull-request](./skills/pull-request/SKILL.md) skill is provided. This is Github specific and conditional on setting up access and instructing in AGENTS.md/CLAUDE.md to send a PR.

#### Include code references in tickets

[/spec](./skills/spec/SKILL.md) and [/tickets](./skills/tickets/SKILL.md) override the original [/to-spec](./vendor/mattpocock/skills/engineering/to-spec/SKILL.md) and [/to-tickets](./vendor/mattpocock/skills/engineering/to-tickets/SKILL.md) so that they include code refrences.

## Engineering discipline

The key to letting agents do more work for you is increasing the engineering discipline.
Agents are perfectly happy to implement linting, ci, e2e tests, etc *if you direct them to*.
The [/implement](./skills/implement/SKILL.md) skill directs the agent to use [/tdd](./vendor/mattpocock/skills/engineering/tdd/SKILL.md).
But the rest is largely project specific and is up to you to specify in your documentation and to spend time implementing these engineering practices.

### Verus proofs

There is a [/verus](./skills/rust/verus/SKILL.md) skill for Rust code that uses the [Verus](https://verus-lang.github.io/verus/guide/) verifier.
It drives the run-verify-edit loop for proof annotations and refuses to change specifications or executable code.
The result is gated by `verus --no-cheating` and by a bundled diff checker that catches the proof shortcuts the flag misses, such as `axiom` and weakened contracts.

This skill is specific to Verus projects rather than general to software delivery, so it lives under `skills/rust/` and `./scripts/install-skills.sh` skips it.
Link it into the agent skill directory when working in a Verus project.

### Github

If you are going to give the agent autonomy to interact with Github, it is better that it doesn't actually appear to be you and that permissions are restricted as much as possible.
If you use the Claude Github app, the interaction will appear to be directly from you and you cannot alter the permissions, only the repos that it has access to.

There is a skill [/github-app](./skills/github-app/SKILL.md) in this repo to help the agent authenticate as Github application rather than as you.
It runs the `gh` CLI with a GitHub App installation token, so the agent uses `gh`'s own commands.
Setup is three App credential files in `~/.config/github-app/`; see the skill's Setup reference.
It needs `gh`, `jq`, `curl`, and OpenSSL.
[ADR 0001](docs/adr/0001-gh-cli-instead-of-rest-scripts.md) records why it uses `gh` instead of bespoke REST scripts, and [GLOSSARY.md](GLOSSARY.md) defines its terms.
This will not work on Claude Code for the Web (cloud) because they block Github requests- you would need to use the Claude Github app there to send a PR or teleport it back to your local Claude first.

### Github Actions CI

There is a [/github-actions-ci](./skills/github-actions-ci/SKILL.md) skill for the purpose of not asking for permission to interact with github actions.
Its check-run helper is bundled with the skill, so the repository being checked
does not need its own CI wrapper script.

Skills name bundled scripts relative to their skill directory, such as
`scripts/check-ci-runs.sh`, so the path resolves in every harness. Only the
`allowed-tools` permission lines use Claude's `${CLAUDE_SKILL_DIR}`.

Note that in Codex skills cannot allow list tools- you need to add things allowed by the skill to the permission rules.
