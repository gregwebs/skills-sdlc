# Orchestration on Antigravity

A custom agent's `model` accepts only the `inherit`, `pro`, and `flash` tiers, so
a role that needs Neon or Helium cannot get it through its agent definition.
Launch workers with `swarm` instead.

Use the `swarm` tool for all subagent launches (rather than `invoke_subagent`) so that every spawned worker is a swarm member and can spawn its own helpers with `swarm` `action: "add"`:
- A `swarm` worker does not load the role's agent definition. Tell it in its brief to read `~/.gemini/config/agents/<role>.md` and act as that role. Tool limits in that definition are advisory, so state any that matter (for example, "do not edit files") in the brief too.
- For the `planner` role, or whenever a higher-capability / Neon model is requested, run `swarm` with `action: "models"` to find the exact Neon (High) model name or display name, then pass `model` set to that Neon (High) model.
- If Neon quota is exhausted or near exhaustion, use Opus instead: run `swarm` with `action: "models"` to find the exact Opus model name and pass that as `model`, and tell the worker in its brief that it is the Opus fallback for an unavailable Neon model so it does not expect Neon-only behaviour.
  - Treat a failed or rate-limited Neon launch, or a quota warning in the response, as near exhaustion. Do not wait for a hard failure before switching.
- For the `implementer` role, or whenever a cheaper executor model is requested, run `swarm` with `action: "models"` to find the exact Helium (Medium) model name or display name, then pass `model` set to that Helium (Medium) model.
- For all other roles, leave `model` unset (uses the coordinator's model) unless a specific model is requested.
- Always omit `fork` on `swarm` `action: "add"` so each worker starts with an empty context.
- Tell each worker in its brief which roster name to `@mention` when reporting back, and use `swarm_wait` (not polling) to wait for replies.
- When a `swarm` worker finishes, land any changes from its `"share"` or `"branch"` workspace before calling `swarm` `action: "kill"`.

If `swarm` is unavailable, use `invoke_subagent` with the role's custom agent.
