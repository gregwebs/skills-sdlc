---
name: orchestration
description: "Orchestrate a workflow with subagents"
allowed-tools:
  - Read
  - Write
  - TodoWrite
  - TaskCreate
  - TaskGet
  - TaskUpdate
  - TaskList
---


# Orchestration

Orchestrate subagents according to this skill.
Do not perform the subagent duties inline.
Do not spend time developing your own understanding other than what is needed for checks and verifications of agent handoffs.

## Artifacts

Artifacts should be passed between sub-agents so they start with a summary of all useful information from other sub-agents: this minimizes re-exploration. Create a task-scoped temporary directory outside the repository. Do not commit its contents. Pass absolute artifact paths between agents.

Instruct agents to edit artifacts incrementally- that way if an agent's session ends prematurely more information is persisted.

## Launch

If a specific subagent (and any listed fallbacks) are unavailable for delegation, stop and ask the user how to proceed.

Start every delegation without inherited conversation history using the empty-context option on the platform.
If you are running in Antigravity (you have the `swarm` tool), read [antigravity.md](./antigravity.md).
Give the sub-agent only its requested action and the artifact or source paths it needs.
Do not paste the conversation transcript into the delegation prompt.

## Reconcile

Always run subagents without blocking- this makes it possible to monitor them.
Reconcile every subagent to see if they are stuck, completed, or running and also to check on their token usage.
File mtime is the most reliable liveness signal. Ask agents to update an artifact file at least every 15 minutes.
Investigate for additional liveness signals (mtime of non-artifact files, e2e tests running, etc) before assuming the agent is not running.
Reconcile at least every 15 minutes- don't wait for a notification without a deadline.
Arm ONE recurring timer BEFORE the first delegation, and keep it armed until the last subagent is reconciled to completion.
If a subagent is stalled, you can stop it and start a new one from artifacts.

## Compact

A subagent should compact after 200k tokens regardless of its total limit.
Compaction can be accomplished by restarting the agent if there are no harness tools available.
When the subagent gets over 150k tokens, tell it to find a convenient stopping point and checkpoint information in the standard artifact files and to write out any additional files that will be helpful to re-read on restart. Restart the agent with instructions to read these files and continue its work.

## Quota expiration

When you or a subagent hit the quota limit, determine the reset time and set a one-shot timer to continue at that time.
If the reset time is unknown, set it for one hour.
On waking, actively monitor the subagent as per **Reconcile** to make sure it restarts.
