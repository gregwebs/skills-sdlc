package agents

planner: #Agent & {
	name:        "planner"
	description: "Produces an implementation plan to handoff to an implementer. Also usable as an architect."

	claude: {
		model:          "opus"
		tools:          ["Read", "Grep", "Glob", "Bash"]
		fallbackModels: ["openai/gpt-5.6-sol", "gpt-5.6-sol"]
	}

	codex: {
		model:                  "gpt-5.6-sol"
		model_reasoning_effort: "high"
		sandbox_mode:           "read-only"
	}

	antigravity: {
		// Planning is where the deeper thinking pays off; pro is the top tier on
		// every plan.
		model:     "pro"
		tools:     ["read_file", "write_file", "search_web", "run_command"]
		mainAgent: false
		subagent:  true
	}
}
