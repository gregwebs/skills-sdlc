---
name: loop-issues
description: Loop through issues/tickets autonomously, using one fresh subagent per issue in sequence.
---

Work through a series of issues until completed or blocked.

The skill invoker must tell you what issues to work.

Use `/orchestration` to manage subagents.
Keep the coordinator focused on triage and handoffs; delegate investigation and
implementation.

## Looping through issues

Work only one issue at a time.

When an issue is completed, inform the user without waiting for a response before starting the next issue.

If access, quota, configuration, etc is blocking you on an issue,
stop rather than attempting every issue against the same blocker.

## Working an issue

The issue workflow defaults to `/implement-simple` but can be specified by the user.

Use `/orchestration` to start a fresh subagent without inherited conversation history.
Give the subagent the issue link, repository and artifact paths, relevant constraints, and this assignment:

Use a separate branch for each issue.

1. Use the issue workflow to implement and finish the issue.
2. Update the issue's progress artifact incrementally. Return a concise status:
   completed, needs operator help, complicated, or error with description. Include
   findings, changes, verification results, branch/worktree and commit/PR links,
   remaining work, and the exact input needed to continue, when applicable.
