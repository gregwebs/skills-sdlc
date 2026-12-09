# skills-sdlc

Agent skills, standards, and scripts for running software delivery with coding
agents.

## GitHub App access

**Installation token**:
A short-lived (one hour) GitHub credential for the App's installation, minted
from the App's private key and handed to `gh` as `GH_TOKEN`.
_Avoid_: App token, access token, PAT

**Token cache**:
The per-installation file `${XDG_CACHE_HOME:-~/.cache}/gh-app/token.<installation-id>`
holding the current installation token and its expiry.
_Avoid_: token store, credential cache

**Wrapper**:
`skills/github-app/scripts/gh-app.sh`, the entry point that runs `gh`, or
an App-authenticated `git push`, as the installation.
_Avoid_: dispatcher, shim, helper

**Non-native operation**:
A GitHub operation with no `gh` command (issue dependencies and sub-issues),
served by a bundled script over `gh api`.
_Avoid_: custom command, extension

## Agents

**Agent definition**:
`agents/<name>.cue` together with its generated `<name>.json` and its
`<name>.md` system prompt: one subagent, described for every platform at once.
_Avoid_: agent config, subagent file

**Platform**:
One coding agent whose agent directory this repository installs into: `claude`,
`codex`, or `antigravity`.
_Avoid_: provider, backend, target

**Role**:
A named subagent job that skills delegate to, such as `planner`, `implementer`,
`coder`, `reviewer`, or `verifier`. An agent definition implements a role on
each platform.
_Avoid_: persona, agent type

**Platform note**:
`skills/<skill>/<platform>.md`: instructions that add to a skill on one
platform only. The skill's `SKILL.md` routes to it in one line, so other
platforms never read it.
_Avoid_: platform override, platform variant
