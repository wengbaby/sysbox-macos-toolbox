# Graph Report - mac工具箱  (2026-12-19)

## Corpus Check
- 104 files · ~89,990 words
- Verdict: corpus is large enough that graph structure adds value.
- Unclassified: 5 file(s) not represented in the graph (top: (none) 5)

## Summary
- 1387 nodes · 2384 edges · 100 communities (83 shown, 17 thin omitted)
- Extraction: 98% EXTRACTED · 2% INFERRED · 0% AMBIGUOUS · INFERRED: 55 edges (avg confidence: 0.91)
- Token cost: 0 input · 0 output

## Graph Freshness
- Built from commit: `68c876f8`
- Run `git rev-parse HEAD` and compare to check if the graph is stale.
- Run `graphify update .` after code changes (no API cost).

## Community Hubs (Navigation)
- active_task.py
- config.py
- get_repo_root
- Component Guidelines
- git.py
- git_context.py
- Phase Index
- Database Guidelines
- Repository Analysis
- colored
- task_store.py
- Command Reference
- session_context.py
- cmd_rename
- get_context_text
- Update Code-Spec - Capture Executable Contracts
- sys
- Colors
- get_tasks_dir
- Thinking Framework: Bayesian Reasoning
- Path
- Trellis Brainstorm
- task_context.py
- add_session.py
- Code Quality Check
- CLIAdapter
- Cross-Layer Thinking Guide
- Forum Channels
- re
- add_session
- Code Reuse Thinking Guide
- Bootstrap Task: Fill Project Development Guidelines
- cli_adapter.py
- Workspace Index
- Progress And Debugging
- Capability Groups
- cmd_create
- Workers And Agent Cards
- Change Local Skills, Commands, Prompts, And Workflows
- Bundled Skills
- Agents
- log.py
- Thinking Guides
- Change Local Context Loading
- Change Local Task Lifecycle
- Change Local Workflow
- Local Context Injection System
- Local Task System
- Trellis Meta
- Triggering Patterns
- Trellis Session Insight
- Workflows
- Change Local Agents
- Change Local Hooks
- Change Local Spec Structure
- Local Multi-Agent Channel Runtime
- Local Spec System
- Local Workflow System
- Local Workspace Memory System
- Platform Files Overview
- Skills, Commands, Prompts, And Workflows
- `trellis mem` CLI Reference
- types.py
- Implement Agent (channel runtime)
- generate_session_content
- AGENTS.md — macOS 工具箱
- trellis-channel
- Add Project-Local Conventions
- Local Customization Overview
- Hooks And Settings
- Continue Current Task
- Start Session
- Check Agent (channel runtime)
- config.yaml
- resolve_session_branch
- TaskInfo
- Local Files Generated After Init
- Local Trellis Architecture Overview
- Finish Work
- Workspace Index - wengbaby
- Trellis on DeepSeek Harness (dsh)
- _convergence_refs
- Common Duplication Patterns
- Common Cross-Layer Mistakes
- build_commit_evidence
- warn_if_parallel_worktree
- configure_encoding
- get_context_json
- Before Implementing Cross-Layer Features
- Mode-Detection Probe Checklist
- Mode-Detection Probe Checklist
- docs/README.md
- journal-1.md

## God Nodes (most connected - your core abstractions)
1. `get_repo_root()` - 54 edges
2. `Colors` - 34 edges
3. `cmd_create()` - 34 edges
4. `colored()` - 27 edges
5. `CLIAdapter` - 23 edges
6. `cmd_archive()` - 23 edges
7. `add_session()` - 22 edges
8. `get_developer()` - 22 edges
9. `get_tasks_dir()` - 22 edges
10. `cmd_rename()` - 22 edges

## Surprising Connections (you probably didn't know these)
- ``task.py create` Sets the Active Pointer` --references--> `resolve_context_key()`  [INFERRED]
  .agents/skills/trellis-meta/references/customize-local/change-task-lifecycle.md → .trellis/scripts/common/active_task.py
- ``task.py create` Sets the Active Pointer` --references--> `set_active_task()`  [INFERRED]
  .agents/skills/trellis-meta/references/customize-local/change-task-lifecycle.md → .trellis/scripts/common/active_task.py
- `resolve_session_branch()` --uses--> `TaskInfo`  [INFERRED]
  .trellis/scripts/add_session.py → .trellis/scripts/common/types.py
- `warn_if_parallel_worktree()` --uses--> `Colors`  [INFERRED]
  .trellis/scripts/add_session.py → .trellis/scripts/common/log.py
- `cmd_add_context()` --uses--> `Colors`  [INFERRED]
  .trellis/scripts/common/task_context.py → .trellis/scripts/common/log.py

## Import Cycles
- None detected.

## Communities (100 total, 17 thin omitted)

### Community 0 - "active_task.py"
Cohesion: 0.09
Nodes (40): `task.py create` Sets the Active Pointer, _active_from_ref(), ActiveTask, _as_dict(), _canonical_task_ref(), clear_active_task(), clear_task_from_sessions(), _context_key() (+32 more)

### Community 1 - "config.py"
Cohesion: 0.07
Nodes (26): coerce_config_bool(), get_codex_dispatch_mode(), _get_config_path(), get_context_injection_limits(), get_default_package(), get_git_packages(), get_max_journal_lines(), get_packages() (+18 more)

### Community 2 - "get_repo_root"
Cohesion: 0.09
Nodes (19): ensure_developer(), init_developer(), show_developer_info(), check_developer(), clear_current_task(), generate_task_date_prefix(), get_active_journal_file(), get_current_task() (+11 more)

### Community 3 - "Component Guidelines"
Cohesion: 0.04
Nodes (41): Accessibility, Common Mistakes, Component Guidelines, Component Structure, Overview, Props Conventions, Styling Patterns, Directory Layout (+33 more)

### Community 4 - "git.py"
Cohesion: 0.08
Nodes (19): branch_exists_locally(), current_branch_name(), has_git_remote(), index_lock_path(), main_worktree_root(), _probe_main_worktree_root(), resolve_default_branch(), run_git() (+11 more)

### Community 5 - "git_context.py"
Cohesion: 0.07
Nodes (20): main(), output_json(), _is_block_scalar(), _next_content_line(), parse_simple_yaml(), _parse_yaml_block(), read_trellis_config(), _skip_indented_body() (+12 more)

### Community 6 - "Phase Index"
Cohesion: 0.05
Nodes (41): 1.0 Create task `[required · once]`, 1.1 Requirement exploration `[required · repeatable]`, 1.2 Research `[optional · repeatable]`, 1.3 Configure context `[required · once]`, 1.4 Activate task `[required · once]`, 1.5 Completion criteria, 2.1 Implement `[required · repeatable]`, 2.2 Quality check `[required · repeatable]` (+33 more)

### Community 7 - "Database Guidelines"
Cohesion: 0.05
Nodes (34): Common Mistakes, Database Guidelines, Migrations, Naming Conventions, Overview, Query Patterns, Directory Layout, Directory Structure (+26 more)

### Community 8 - "Repository Analysis"
Cohesion: 0.05
Nodes (32): ABCoder, GitNexus, Install, Install and Index, MCP Server Command, MCP Server Command, MCP Setup, Parse Repositories (+24 more)

### Community 9 - "colored"
Cohesion: 0.11
Nodes (15): describe_json_read_failure(), read_json(), read_json_checked(), write_json(), write_text_atomic(), colored(), cmd_add_subtask(), cmd_remove_subtask() (+7 more)

### Community 10 - "task_store.py"
Cohesion: 0.11
Nodes (13): get_hooks(), cmd_archive(), archive_destination_for(), archive_task_complete(), archive_task_dir(), _decode_hook_output(), find_task_by_name(), is_within_tasks_dir() (+5 more)

### Community 11 - "Command Reference"
Cohesion: 0.07
Nodes (28): Chat Messages, Command Reference, `context add` / `context delete` / `context list`, Context / Title, Create / List, `create <name>`, Event Model, Forum Channels (+20 more)

### Community 12 - "session_context.py"
Cohesion: 0.13
Nodes (18): _collect_git_repo_info(), _collect_package_git_info(), _compare_prerelease(), _compare_versions(), _discover_child_git_repos(), is_candidate_dir(), scan(), _extract_available_update_version() (+10 more)

### Community 13 - "cmd_rename"
Cohesion: 0.10
Nodes (14): _apply_rename(), cmd_rename(), ensure_tasks_dir(), _find_archived_task_by_dir_name(), _has_subagent_platform(), _plan_backrefs(), _plan_jsonl_rewrites(), _plan_reported_refs() (+6 more)

### Community 14 - "get_context_text"
Cohesion: 0.12
Nodes (12): get_current_task_source(), _append_package_git_context(), _append_root_git_context(), _collect_root_git_info(), get_context_record_json(), get_context_text(), _print_task_tree(), get_context_text_record() (+4 more)

### Community 15 - "Update Code-Spec - Capture Executable Contracts"
Cohesion: 0.08
Nodes (25): Adding a Common Mistake, Adding a Design Decision, Adding a Forbidden Pattern, Adding a Gotcha, Adding a New Pattern, Adding a Project Convention, Code-Spec First Rule (CRITICAL), Core Philosophy (+17 more)

### Community 16 - "sys"
Cohesion: 0.18
Nodes (12): main(), cmd_archive(), cmd_create(), cmd_start(), cmd_sync(), _get_linear_issue(), _linearis(), _load_config() (+4 more)

### Community 17 - "Colors"
Cohesion: 0.20
Nodes (12): Colors, cmd_list_context(), cmd_current(), cmd_finish(), cmd_list(), cmd_list_archive(), _print_task(), cmd_start() (+4 more)

### Community 18 - "get_tasks_dir"
Cohesion: 0.17
Nodes (8): get_tasks_dir(), format_task_stats(), get_task_stats(), list_my_tasks(), list_pending_tasks(), list_tasks_by_assignee(), list_tasks_by_status(), _task_to_dict()

### Community 19 - "Thinking Framework: Bayesian Reasoning"
Cohesion: 0.11
Nodes (17): 1. Root Cause Category, 2. Why Fixes Failed (if applicable), 3. Prevention Mechanisms, 4. Systematic Expansion, 5. Knowledge Capture, After Analysis: Immediate Actions, Analysis Framework, Break the Loop - Deep Bug Analysis (+9 more)

### Community 20 - "Path"
Cohesion: 0.16
Nodes (9): classify_record(), content_at_head(), find_marker_entries(), get_current_session(), max_local_session(), _max_session_across_refs(), _max_session_in_journal(), _repo_relative() (+1 more)

### Community 21 - "Trellis Brainstorm"
Cohesion: 0.12
Nodes (16): Artifact Rules, Non-Negotiable Evidence Rule, Non-Negotiable Planning Contract, Planning Flow, PRD Convergence Pass, Preconditions, Quality Bar, Question Rules (+8 more)

### Community 22 - "task_context.py"
Cohesion: 0.16
Nodes (6): cmd_add_context(), cmd_validate(), curated_entry_count(), _is_exempt_from_code_file_warning(), _resolve_context_entry_path(), _validate_jsonl()

### Community 23 - "add_session.py"
Cohesion: 0.16
Nodes (8): compute_legacy_fingerprint(), compute_record_fingerprint(), _entry_date_at(), _fingerprint_payload(), _hash_payload(), _normalize_text(), render_legacy_marker(), resolve_effective_marker()

### Community 24 - "Code Quality Check"
Cohesion: 0.12
Nodes (15): A. Data Flow (changes touch 3+ layers), B. Code Reuse (modifying constants, creating utilities), C. Import/Dependency (creating new files), Code Quality, Code Quality Check, D. Same-Layer Consistency, Scope Discipline, Spec Sync (+7 more)

### Community 26 - "Cross-Layer Thinking Guide"
Cohesion: 0.12
Nodes (16): Checklist: After Adding A New Event Kind Or Field, Checklist: After Modifying A Runtime-Parsed Template, Checklist: After Modifying A Runtime-Parsed Template, Checklist: After Modifying Any Command Template, Checklist: After Modifying Any Command Template, Checklist: Before Editing Versioned Docs, Checklist for Cross-Layer Features, Cross-Layer Thinking Guide (+8 more)

### Community 27 - "Forum Channels"
Cohesion: 0.13
Nodes (14): Add Context, Context, Create A Forum Channel, Delete Context, Deletion Discipline, Forum Channels, Forum vs Regular Channel, Internal Changelog Pattern (+6 more)

### Community 28 - "re"
Cohesion: 0.14
Nodes (7): count_journal_files(), _extract_journal_num(), format_commit_display(), get_latest_journal_info(), index_has_session_row(), _max_session_in_index(), update_index()

### Community 29 - "add_session"
Cohesion: 0.14
Nodes (7): add_session(), _auto_commit_workspace(), create_new_journal_file(), parse_commit_tokens(), parse_subject_overrides(), _print_commit_checkpoint(), render_marker()

### Community 30 - "Code Reuse Thinking Guide"
Cohesion: 0.14
Nodes (14): After Batch Modifications, Before Writing New Code, Checklist Before Commit, Code Reuse Thinking Guide, Gotcha: Asymmetric Mechanisms Producing Same Output, Gotcha: Python if/elif/else Exhaustive Check, Quick Checklist for New Scripts, Reducers Should Use Exhaustive Structure (+6 more)

### Community 31 - "Bootstrap Task: Fill Project Development Guidelines"
Cohesion: 0.14
Nodes (13): Backend guidelines, Bootstrap Task: Fill Project Development Guidelines, Completion, Frontend guidelines, How to fill the spec, Quick explainer of the runtime (share when they ask "why do we need spec at all"), Spec files to populate, Status (update the checkboxes as you complete each item) (+5 more)

### Community 32 - "cli_adapter.py"
Cohesion: 0.20
Nodes (4): detect_platform(), get_cli_adapter(), get_cli_adapter_auto(), _has_other_platform_dir()

### Community 33 - "Workspace Index"
Cohesion: 0.17
Nodes (11): Active Developers, File Structure, For New Developers, For Returning Developers, Getting Started, Guidelines, Journal File Rules, Overview (+3 more)

### Community 34 - "Progress And Debugging"
Cohesion: 0.18
Nodes (10): Auditing `events.jsonl` — Use Subcommands, Not `grep`, Common Failures, Forum channels: never parse `events.jsonl` directly, Pretty vs `--raw`, Progress And Debugging, Progress Event Interpretation, Rebuild Streaming Text, Stalled Worker Diagnosis (+2 more)

### Community 35 - "Capability Groups"
Cohesion: 0.18
Nodes (10): Capability Groups, Decision Rules When Modifying Platform Files, Main-Session Workflow Platforms, Matrix, Native Trellis Sub-Agent Tool, `.omp/` — Oh My Pi (OMP), Platform File Map, Shared `.agents/skills/` (+2 more)

### Community 37 - "cmd_create"
Cohesion: 0.18
Nodes (6): cmd_create(), _default_prd_content(), _ensure_children_list(), _parse_meta_pairs(), _slugify(), strip_blank()

### Community 38 - "Workers And Agent Cards"
Cohesion: 0.20
Nodes (9): Agent Cards, Context Injection, Hard Interrupt — `kill` + `--resume`, Names And Routing, Soft Interrupt — `interrupt`, Spawn, Worker Inbox APIs, Worker OOM Guard (+1 more)

### Community 39 - "Change Local Skills, Commands, Prompts, And Workflows"
Cohesion: 0.20
Nodes (9): Add A Project-Local Skill, Bundled vs. Project-Local, Change Local Skills, Commands, Prompts, And Workflows, Common Paths, Modify A Command/Prompt/Workflow, Modify A Skill, Notes, Read These Files First (+1 more)

### Community 40 - "Bundled Skills"
Cohesion: 0.20
Nodes (9): Adding a New Bundled Skill, Bundled Skills, Current Bundled Skills (v0.6.0), Dispatch Wiring (Code Path), Operating Rules, Overriding a Bundled Skill Locally, Removing a Bundled Skill From a Project, What Counts As Bundled (vs. Adjacent Concepts) (+1 more)

### Community 41 - "Agents"
Cohesion: 0.20
Nodes (9): agent pull, Agent Responsibilities, Agents, Common Paths, Do Not Default To Editing Upstream Templates, hook push, Local Change Scenarios, Modification Principles (+1 more)

### Community 42 - "log.py"
Cohesion: 0.20
Nodes (4): log_error(), log_info(), log_success(), log_warn()

### Community 43 - "Thinking Guides"
Cohesion: 0.20
Nodes (10): Available Guides, Contributing, How to Use This Directory, Pre-Modification Rule (CRITICAL), Quick Reference: Thinking Triggers, Thinking Guides, When to Think About Code Reuse, When to Think About Cross-Layer Issues (+2 more)

### Community 44 - "Change Local Context Loading"
Cohesion: 0.22
Nodes (8): Change Local Context Loading, Change Session Context, Change Sub-Agent Context, Common Needs And Edit Points, Context Sources, JSONL Rules, Read These Files First, Troubleshooting Order

### Community 45 - "Change Local Task Lifecycle"
Cohesion: 0.22
Nodes (8): Change Active Task, Change Local Task Lifecycle, Change Task Fields, Common Needs And Edit Points, Do Not, lifecycle hooks, Modification Steps, Read These Files First

### Community 46 - "Change Local Workflow"
Cohesion: 0.22
Nodes (8): Change Local Workflow, Common Needs And Edit Points, Example: One Platform Does Not Use Sub-Agents, Example: Relax Task Creation Requirements, Modification Steps, Notes, Read These Files First, `/trellis:continue` Route Table

### Community 47 - "Local Context Injection System"
Cohesion: 0.22
Nodes (8): Active Task And Context Key, Injected Context Types, JSONL Reading Rules, Local Context Injection System, Local Customization Points, session-start, sub-agent context, workflow-state

### Community 48 - "Local Task System"
Cohesion: 0.22
Nodes (8): Active Task, Common Commands, JSONL Context, Local Customization Points, Local Task System, Parent / Child Task Trees, Task Directory Structure, `task.json`

### Community 49 - "Trellis Meta"
Cohesion: 0.22
Nodes (8): Current Rules, Do Not, How To Use, Local Architecture, Local Customization, Platform Files, References, Trellis Meta

### Community 50 - "Triggering Patterns"
Cohesion: 0.22
Nodes (8): Anti-patterns: do NOT reach for `mem` here, Cross-session continuation, Decision retrieval, Familiar-bug debugging, Finish-work retrospective (on demand), Past-solution recall, Self-pattern spotting, Triggering Patterns

### Community 51 - "Trellis Session Insight"
Cohesion: 0.22
Nodes (8): How to call it, Out of scope, Trellis Session Insight, Triggering patterns, What to do with what `mem` returns, What `trellis mem` is, When NOT to reach for it, When to reach for it

### Community 52 - "Workflows"
Cohesion: 0.25
Nodes (7): Pattern A: Multi-round Brainstorm, Pattern B: Implement / Check Agent, Pattern C: Parallel Reviewers, Pattern D: One-shot Worker, Pattern E: Forum Channel, Pattern F: Take Over Existing Thread, Workflows

### Community 53 - "Change Local Agents"
Cohesion: 0.25
Nodes (7): Agent Pull Platforms, Change Local Agents, Common Needs, Common Paths, Hook Push Platforms, Modification Principles, Read These Files First

### Community 54 - "Change Local Hooks"
Cohesion: 0.25
Nodes (7): Change Local Hooks, Common Hook Types, Example: Agent Did Not Read JSONL, Example: Change New-Session Injection Content, Modification Steps, Notes, Read These Files First

### Community 55 - "Change Local Spec Structure"
Cohesion: 0.25
Nodes (7): Add A Spec Layer, Change Local Spec Structure, Change Monorepo Packages, Common Needs, Notes, Read These Files First, Update Context

### Community 56 - "Local Multi-Agent Channel Runtime"
Cohesion: 0.25
Nodes (7): Core Paths, Customization Points, Local Multi-Agent Channel Runtime, Local System Model, Relationship To Other Local Layers, Runtime Usage, When To Reach For The Channel Runtime

### Community 57 - "Local Spec System"
Cohesion: 0.25
Nodes (7): Boundaries, Directory Model, How Specs Enter Tasks, Local Customization Points, Local Spec System, Package Configuration, What Specs Should Contain

### Community 58 - "Local Workflow System"
Cohesion: 0.25
Nodes (7): Current Phase Model, File Responsibilities, Local Modification Patterns, Local Workflow System, Relationship To Platform Files, Skill Routing, Workflow-State Prompt Blocks

### Community 59 - "Local Workspace Memory System"
Cohesion: 0.25
Nodes (7): AI Usage Rules, Developer Identity, Directory Structure, Journal, Local Customization Points, Local Workspace Memory System, Relationship Between Workspace Memory And Tasks

### Community 60 - "Platform Files Overview"
Cohesion: 0.25
Nodes (7): 1. Hook / Extension Driven, 2. Agent Prelude / Pull-Based, 3. Main-Session Workflow, Local Modification Order, Platform File Categories, Platform Files Overview, Three Platform Integration Modes

### Community 61 - "Skills, Commands, Prompts, And Workflows"
Cohesion: 0.25
Nodes (7): Command/Prompt/Workflow Structure, Common Paths, Conceptual Differences, Local Change Scenarios, Modification Principles, Skill Structure, Skills, Commands, Prompts, And Workflows

### Community 62 - "`trellis mem` CLI Reference"
Cohesion: 0.25
Nodes (7): Caveats, Common one-liners, Flags (apply where meaningful), Output shapes, Subcommands, `trellis mem` CLI Reference, When you need more than this reference

### Community 64 - "Implement Agent (channel runtime)"
Cohesion: 0.25
Nodes (7): Code Standards, Context, Core Responsibilities, Forbidden Operations, Implement Agent (channel runtime), Report Format, Workflow

### Community 65 - "generate_session_content"
Cohesion: 0.29
Nodes (4): escape_markdown_cell(), generate_session_content(), _render_bullet_section(), _render_main_changes()

### Community 66 - "AGENTS.md — macOS 工具箱"
Cohesion: 0.29
Nodes (5): AGENTS.md — macOS 工具箱, Gemini 对话索引, 工作约定, 文档索引, macOS 工具箱

### Community 67 - "trellis-channel"
Cohesion: 0.29
Nodes (6): Core Rules, First Commands, Not For, Reference Files, Route By User Intent, trellis-channel

### Community 68 - "Add Project-Local Conventions"
Cohesion: 0.29
Nodes (6): Add Project-Local Conventions, Create A Project-Local Skill, Do Not Store Project-Private Rules In `trellis-meta`, Make The Current Task Use New Conventions, Where To Put Things, Write To `.trellis/spec/`

### Community 69 - "Local Customization Overview"
Cohesion: 0.29
Nodes (6): First Determine What The User Actually Wants To Change, General Operation Order, Local Customization Overview, Local File Priority, Things Not To Do By Default, When To Inspect Upstream Source

### Community 70 - "Hooks And Settings"
Cohesion: 0.29
Nodes (6): Hook Script Types, Hooks And Settings, Local Change Scenarios, Modification Principles, Settings Responsibilities, Troubleshooting Path

### Community 71 - "Continue Current Task"
Cohesion: 0.29
Nodes (6): Continue Current Task, Reference, Step 1: Load Current Context, Step 2: Load the Phase Index, Step 3: Decide Where You Are, Step 4: Load the Specific Step

### Community 72 - "Start Session"
Cohesion: 0.29
Nodes (6): Skill routing (quick reference), Start Session, Step 1: Current state, Step 2: Workflow overview, Step 3: Guideline indexes, Step 4: Decide next action

### Community 73 - "Check Agent (channel runtime)"
Cohesion: 0.29
Nodes (6): Check Agent (channel runtime), Context, Core Responsibilities, Forbidden Operations, Report Format, Workflow

### Community 74 - "config.yaml"
Cohesion: 0.29
Nodes (6): channel, worker_guard, max_journal_lines, session_commit_message, idle_timeout, max_live_workers

### Community 75 - "resolve_session_branch"
Cohesion: 0.29
Nodes (4): branch_ref_exists(), get_current_git_branch(), main(), resolve_session_branch()

### Community 77 - "Local Files Generated After Init"
Cohesion: 0.33
Nodes (5): Local Customization Boundaries, Local Files Generated After Init, Meaning Of Template Hashes, Platform Directories, `.trellis/`

### Community 78 - "Local Trellis Architecture Overview"
Cohesion: 0.33
Nodes (5): AI Customization Principles, Core Paths, How To Use This Directory, Local System Model, Local Trellis Architecture Overview

### Community 79 - "Finish Work"
Cohesion: 0.33
Nodes (5): Finish Work, Step 1: Survey current state, Step 2: Sanity check — classify dirty paths, Step 3: Archive task(s), Step 4: Record session journal

### Community 81 - "Workspace Index - wengbaby"
Cohesion: 0.33
Nodes (5): Active Documents, Current Status, Notes, Session History, Workspace Index - wengbaby

### Community 82 - "Trellis on DeepSeek Harness (dsh)"
Cohesion: 0.40
Nodes (4): File map, Notes, Quick start, Trellis on DeepSeek Harness (dsh)

### Community 84 - "Common Duplication Patterns"
Cohesion: 0.40
Nodes (5): Common Duplication Patterns, Pattern 1: Copy-Paste Functions, Pattern 2: Similar Components, Pattern 3: Repeated Constants, Pattern 4: Repeated Payload Field Extraction

### Community 85 - "Common Cross-Layer Mistakes"
Cohesion: 0.40
Nodes (5): Common Cross-Layer Mistakes, Mistake 1: Implicit Format Assumptions, Mistake 2: Scattered Validation, Mistake 3: Leaky Abstractions, Mistake 4: Every Consumer Parses The Same Payload

### Community 92 - "Before Implementing Cross-Layer Features"
Cohesion: 0.50
Nodes (4): Before Implementing Cross-Layer Features, Step 1: Map the Data Flow, Step 2: Identify Boundaries, Step 3: Define Contracts

### Community 94 - "Mode-Detection Probe Checklist"
Cohesion: 0.67
Nodes (3): After implementing:, Before implementing:, Mode-Detection Probe Checklist

### Community 95 - "Mode-Detection Probe Checklist"
Cohesion: 0.67
Nodes (3): After implementing:, Before implementing:, Mode-Detection Probe Checklist

## Knowledge Gaps
- **17 thin communities (<3 nodes) omitted from report** — run `graphify query` to explore isolated nodes.

## Suggested Questions
_Questions this graph is uniquely positioned to answer:_

- **Why does `CLIAdapter` connect `CLIAdapter` to `cli_adapter.py`, `.get_config_dir`, `.cli_name`, `.build_resume_command`, `.get_agent_name`?**
  _High betweenness centrality (0.039) - this node is a cross-community bridge._
- **Are the 29 inferred relationships involving `Colors` (e.g. with `warn_if_parallel_worktree()` and `cmd_add_context()`) actually correct?**
  _`Colors` has 29 INFERRED edges - model-reasoned connections that need verification._
- **Should `active_task.py` be split into smaller, more focused modules?**
  _Cohesion score 0.08978174603174603 - nodes in this community are weakly interconnected._
- **Why does `get_repo_root()` connect `get_repo_root` to `config.py`, `cmd_create`, `git_context.py`, `colored`, `task_store.py`, `session_context.py`, `cmd_rename`, `get_context_text`, `Colors`, `get_tasks_dir`, `task_context.py`, `get_context_json`?**
  _High betweenness centrality (0.025) - this node is a cross-community bridge._
- **Are the 3 inferred relationships involving `cmd_create()` (e.g. with `Colors` and `.description()`) actually correct?**
  _`cmd_create()` has 3 INFERRED edges - model-reasoned connections that need verification._
- **Should `config.py` be split into smaller, more focused modules?**
  _Cohesion score 0.07320024198427103 - nodes in this community are weakly interconnected._
- **Why does `set_active_task()` connect `active_task.py` to `get_repo_root`, `task_store.py`, `cmd_create`?**
  _High betweenness centrality (0.016) - this node is a cross-community bridge._