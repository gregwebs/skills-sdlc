## Duplication

Some skill information is duplicated to leverage mattpocock/skills but alter/override flows.
We document this in the metadata section of the skill.

```
metadata:
  inlined-from:
```

Checks for drift are done with

```
./scripts/check-skill-inlines.sh
```

### Instruction ownership and provenance

Skills that copy or behaviorally adapt upstream sections declare
`metadata.inlined-from`: an absolute, `~/`, or explicit `./`/`../` upstream
`SKILL.md`, exact parent heading, scope SHA-256, and source/local heading pairs.
Dot-relative paths resolve from the declaring `SKILL.md`; bare relative paths
remain invalid. Context pointers, delegation, and locally owned replacements
are not inlining.

Validation requires the pinned `vendor/mattpocock` submodule initialized, not
an independently installed home-directory copy. Run `git submodule update --init
--recursive` after cloning or pulling a changed gitlink.

Run `./scripts/check-skill-inlines.sh` to validate all tracked records, or pass
specific `SKILL.md` paths for fixtures. On drift, review the named upstream
scope and local components, port or intentionally decline the behavior, then
refresh the digest. Parent-scope hashes also detect inserted sibling sections;
never refresh a digest merely to silence the checker.


## Platform notes

Skills are shared by every platform, so keep `SKILL.md` platform-neutral and
name roles, not agents. Put instructions that only one platform can follow,
such as its own tool names, in `skills/<skill>/<platform>.md`, named after the
platform (`antigravity.md`, not `gemini.md`). Route to it from `SKILL.md` with
one line that names both the platform and a tool only it has:

```
If you are running in Antigravity (you have the `swarm` tool), read [antigravity.md](./antigravity.md).
```


## Command interface tests

Skills name bundled scripts by a path relative to their skill directory, for
example `scripts/gh-app.sh`, and state that once. Never use a repository-local
(`./scripts/...`) or absolute path, or `${CLAUDE_SKILL_DIR}`: only Claude
expands it, and these skills are shared with other harnesses. The exception is
`allowed-tools`, Claude's permission syntax, which keeps the placeholder.
`./test/repository-interface.sh` enforces this.

GitHub App work goes through the bundled wrapper `scripts/gh-app.sh`, which
exports an App installation token and runs `gh` unchanged. Pushes, which `gh`
has no command for, use `scripts/gh-app-push.sh`, which mints the same token
and carries the branch guards. Sibling skills call them as
`../github-app/scripts/gh-app.sh` and `.../gh-app-push.sh`, paths that resolve
both in this repository and in installed skill directories. Issue dependencies and
sub-issues, which `gh` has no command for, use the bundled
`gh-app-issue-dependency.sh` and `gh-app-issue-sub-issue.sh`. See
[ADR 0001](docs/adr/0001-gh-cli-instead-of-rest-scripts.md). The
GitHub Actions skill exposes its bundled checker directly through
`scripts/check-ci-runs.sh`, so target repositories do not
need to provide a wrapper. The Verus skill exposes its cheat checker the same
way, as `scripts/check-verus-cheats.sh`; it compares the
pre-edit and current files and needs no Verus installation. That skill is
Rust-specific and lives at `skills/rust/verus`, which `./scripts/install-skills.sh`
skips because it only links top-level skill directories. Smoke-test these
interfaces with:

```text
/github-app        -> bundled scripts/gh-app.sh -> gh
                   -> bundled scripts/gh-app-push.sh -> git push
/github-actions-ci -> bundled scripts/check-ci-runs.sh
/verus             -> bundled scripts/check-verus-cheats.sh
```

```sh
./test/repository-interface.sh
./test/gh-app.sh
./test/gh-app-issue-dependency.sh
./test/check-ci-runs.sh
./test/check-verus-cheats.sh
```

`./test/gh-app.sh` and `./test/gh-app-issue-dependency.sh` stub `gh` on `PATH`
and the token mint's HTTP call, so they need no network, `gh`, or App
credentials. They cover the token cache, argument passthrough, `git push`
authentication, and the exact `gh api` calls of the dependency and sub-issue
scripts. `./test/gh-app.sh` also wraps `git` on `PATH` to record the push
invocation before running real `git`. That is a second seam, beyond the single
stubbed process boundary the design assumed: the credential helper and token
are only observable at the push invocation itself, so a successful push alone
would not prove them.

`./test/check-ci-runs.sh` is a fixture-driven functional test (stubbed GitHub API,
no network) covering the checker's exit codes, including the "no GitHub Actions
checks apply to this commit" classification. `./test/check-verus-cheats.sh`
is fixture-driven too, covering each proof shortcut the checker must reject.

For local validation, run: `./test/all.sh`

When updating the submodule, review upstream behavior and provenance scopes
before committing the new gitlink. Never edit vendored files in place or track
a floating branch.

The contract needs `jq`, Bash, OpenSSL, and the initialized skills named by
provenance. ShellCheck and optional skill validation need separately installed
tools; report unavailable tools rather than treating CI as coverage.
