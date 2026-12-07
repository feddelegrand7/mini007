# mini007 (development version)

- Printing a `Workflow`'s `$run_history` now shows each run as it happened:
  the request, then what each Station returned, once. The final output used
  to be printed twice, as the run's output and as the last Station's. The
  records still have `$input`, `$output`, `$steps` and `$trace`, and each
  `$trace` entry gains `$handler`, what ran the Station (an agent and its
  model, or a function).
- `Workflow$visualize()` no longer draws a function Station as an agent that
  its code does not use. The `intake` Station of the workflows
  `ArchitectAgent` builds was drawn as the architect itself.

# mini007 0.6.0

#### TaskAgent: long, multi-step tasks

- New `TaskAgent` class, a `ReActAgent` built to carry a long task through
  to the end. For a task with several steps it first writes a todo list
  (built-in `write_todos` tool), then works through it, marking each item
  `in_progress` and `done`. The list is in `$todos` (`$print_todos()`).
- Rounds: when the agent answers while items of its todo list are not done,
  it is sent back to work on them, up to `max_rounds` rounds. `$trace`
  covers every round, and `$last_task` sums the task up.
- Notes: the agent saves what it will need later with `save_note` and reads
  it back with `read_note`. With a `workspace` folder, notes are also
  Markdown files there, loaded again by the next `TaskAgent` that uses the
  folder. `$clear_notes()` deletes them.
- Compaction: before each round, a conversation longer than
  `max_context_tokens` has its older part replaced by a summary, written on
  a blank copy of the chat (its cost is added to the agent's); the last
  `keep_recent` messages are kept. `$compact()` does it on demand.
- Tool approval: calls to the tools named in `require_approval` wait for a
  human's yes, no or always (do not ask again for this tool), in the
  console or through your own `approve` function. A refused call is
  reported to the LLM, which carries on without it.
- While streaming, it also sends `"round_started"`, `"todos_updated"` and
  `"context_compacted"` events.

#### Code mode

- `$set_code_mode()` (every agent has it): the agent's tools are no longer
  offered one by one; the LLM gets a single tool, `run_r_code`, and writes R
  code that calls them as R functions and combines their results, often in
  one call instead of one per item. A paragraph asking for that is added to
  the system prompt while code mode is on.
- The code runs in this R session, in an environment kept between calls
  (by default a child of the global environment, or the `envir` you give).
  Printed output, messages and warnings go back to the LLM; an error goes
  back with the output printed before it; a call is stopped after `timeout`
  seconds. The code is not sandboxed: use it with models you trust, or with
  a `TaskAgent` that asks before each `run_r_code` call.

#### Workflow checkpoints

- `Workflow$run(input, checkpoint = "run.rds")` saves the run after every
  step. After a failure, an interruption or a restart of R, rebuild the
  workflow and call `$resume_from("run.rds")`: the run goes on from the
  Station that did not finish, and the Stations already done (and their LLM
  calls) are not run again. Running the same script again with the same
  input picks the run up by itself.
- Runs paused for a human (`hitl_mode = "pause"`) are saved too:
  `$resume_from()` gives the pending request back, or answers it with
  `action` (and `value`).
- A checkpoint holds plain data only: the steps' inputs and outputs and
  what to run next, never agents, functions or credentials.

#### Other changes

- Removing a tool from an agent now also removes it from the LLM: ellmer's
  `$register_tools()` only adds tools, so a removed tool could still be
  called.

#### Drawing workflows and plans

- `Workflow$visualize()` has a new look. It is drawn left to right
  (`$visualize("TB")` for top to bottom), each Station is a card showing
  what runs it (an Agent and its model, a wrapped Workflow or a function),
  its description, retries and fallback, and the run's **Start** and
  **End** are shown.
- Conditional Routes show their condition's code, or the new `label`
  argument of `$add_route()`, and the Route taken when no condition
  matches is labelled "otherwise".
- Parallel groups are drawn in a box, with a merge point before the next
  Station; the Routes of the Station that starts a group, which are never
  followed, are no longer drawn as if they were.
- The issues `$validate()` reports are shown on the graph: Stations that
  never run, loops the run can never leave, and Routes that are never
  followed.
- Fix: names, descriptions and conditions with an apostrophe or a double
  quote no longer break the graph.
- `LeadAgent$visualize_plan()` has the same look: the request, then one
  card per step (the agent, its model and its subtask, in full when
  hovered), linked by the response each step hands to the next, then the
  answer. Steps a human reviews (`$set_hitl()`) are outlined in amber, and
  `$visualize_plan("TB")` draws the plan top to bottom. Subtasks with an
  apostrophe no longer break the graph.

#### Fixes and tests

- `LeadAgent` no longer splits a simple request into many subtasks for the
  same agent: a single question, such as "What are the dangers threatening
  the Barbary macaque in Algeria?", could become up to eight research
  subtasks, and is now one. A new subtask starts only when
  the work moves to another agent or needs the result of a previous step.
  The planner now sees the registered agents (names and instructions), and
  it no longer answers a question itself instead of planning it.

- Fix: when the code run by `Agent$generate_execute_r_code()` fails, the
  error message is now kept in `execution_error`. It used to be lost.
- The tests now run in `R CMD check` and with covr (the package had no
  `tests/testthat.R`), and new tests bring coverage above 90%.

#### Checking a workflow

- `Workflow$validate()` checks a workflow without running it: loops the
  run can never leave and a workflow without Stations (errors), and
  Stations that never run, Routes that are never followed, or a Station
  that starts several parallel groups (warnings). Wrapped workflows are
  checked too. It returns the issues as a data frame.
- `Workflow$run()` refuses to start a workflow that could never end
  (error class `mini007_invalid_workflow`), instead of calling its agents
  until the 500-step limit.
- Fix: the Station a parallel group starts from (`from` in
  `$add_parallel_group()`) is now run, and the group's Stations get its
  output, as documented. It used to be skipped, so the group got the
  Station's input. It runs in the same step as the group, so step numbers
  (eg. in `$set_hitl()`) are unchanged, and a HITL pause at that step still
  reviews the group's merged result. Workflows that start groups from a
  pass-through Station such as `identity` give the same results.

#### Asking the user

- `ask_human_tool()` gives an agent a tool to ask the user a question in
  the middle of its run, with suggested answers to pick from. The question
  is asked in the console, or through `ask`, a `function(question,
  options)` (the same interface as `ArchitectAgent`'s questions), to get
  the answers from a Shiny app or a script. When no one can answer, or the
  answer is empty, the agent is told to decide on its own and say what it
  assumed.

#### Agents as tools

- `$as_tool()` wraps an agent in an ellmer tool, so that a `ReActAgent`
  (or any agent with tools) can call it in its tool loop and decide on its
  own which agent to ask, how often and in what order. It works for
  `Agent`, `ReActAgent`, `LeadAgent`, `RouterAgent` and `WorkflowAgent` (so
  a whole `Workflow` can be a tool). Each agent keeps its own history, cost
  and budget; `fresh = TRUE` clears its history before each call.
- In parallel runs, agents called as tools also get their conversation and
  cost back from the daemons.

#### Structured output

- `Agent$invoke()` takes a `type`, built with ellmer's `type_*()`
  functions, and returns structured data instead of text: a list for an
  object, a data frame for an array of objects. It uses ellmer's
  structured output feature (`$chat_structured()`), so the agent's history,
  cost and budget work as usual. The answer is kept in the history as JSON.
- An agent with tools, including a `ReActAgent`, first answers with its
  tools, then a second call without tools turns that answer into the
  structure.

#### Fixes to costs, budgets and parallel runs

- An agent's cost no longer drops when its history is edited:
  `reset_conversation_history()`, `keep_last_n_messages()`,
  `clear_and_summarise_messages()` or assigning `$messages` used to erase
  what was spent (letting an agent run past its budget), or turn the cost
  into `NA` (which switched the budget off). `$cost` and
  `get_usage_stats()` now count everything spent.
- `$cost` keeps six decimals instead of four, so the cost of cheap calls is
  no longer shown as 0. `get_usage_stats()` reads the current cost instead
  of the last one stored.
- The `warn_at` notice is given once per budget, as documented, instead of
  before every call.
- `Agent$new()` checks that `budget` is a single non-negative number.
- `LeadAgent$new()` takes a `budget`, and a `LeadAgent` now tracks the cost
  of its own calls (planning, matching, judging, synthesising) and enforces
  its budget on them. Its `$cost` used to stay `NA`.
- Parallel runs (`Workflow` parallel groups, `LeadAgent$broadcast(parallel =
  TRUE)`): each daemon works on a copy of the agents, and their
  conversation, cost and traces are now copied back, so budgets keep
  counting across parallel runs. This covers agents used through a function
  handler, a `LeadAgent`, a `RouterAgent` or a wrapped `Workflow` too.
  Prices set with `set_prices()` now also apply in the daemons.
- A failing parallel station or agent now fails the run with an error of
  class `mini007_parallel_error` listing each failure; its error message
  used to be passed on as if it were the station's output.
- mirai daemons are shared by the whole R session. Calling `$set_daemons()`
  on a second `Workflow` or `LeadAgent` (or building a second parallel
  workflow with `ArchitectAgent`) no longer fails with "daemons already
  set": it resizes the shared pool.

#### Designing workflows

- New `ArchitectAgent`: an agent that designs and builds a multi-agent
  `Workflow` for you. `$design(goal)` interviews you one question at a time
  (the task and its prompts, the expected output, whether cost, reliability
  or speed matters most, which models to use, how many agents, a budget, a
  review step, parallelism), shows a blueprint, revises it on your feedback
  and builds it once you approve.
- The blueprint gives each agent a system prompt, a task, one of the models
  you passed in `models`, an effort level (`"low"`, `"medium"` or `"high"`),
  its tools and the agents whose results it needs. Agents that do not
  depend on each other share a stage and run as a parallel group.
- Tools: the architect assigns the ellmer tools you pass in `toolbox`, and
  when none fits a need it proposes a new tool and writes its R code.
  `$design()` shows the code and asks before running it; code that fails to
  run is rewritten with the error. Agents with tools are built as
  `ReActAgent`s, and created tools join the toolbox for later designs.
  `allow_new_tools = FALSE` restricts the architect to your toolbox.
- The steps are also available one by one: `$interview()`,
  `$draft_blueprint()`, `$revise(feedback)`, `$write_tools()` and
  `$build(parallel = TRUE)`.
  The questions go through `ask`, a `function(question, options)`, so they
  can come from somewhere other than the console.

#### Plan-and-execute

- New `Agent$plan_and_execute(prompt, max_steps = 6)`: the agent first
  makes a plan (one LLM call that returns the ordered steps, with the
  agent's tools listed but not callable), then carries out the steps in
  order, each one able to use the agent's tools and the earlier results, and
  finally combines the results into the answer. Usually cheaper and more
  predictable than a `ReActAgent` loop, but the plan is not revised along
  the way.
- `$last_plan` keeps the plan, each step's result and the final answer.
- Every `Agent` subclass inherits it. Messages, cost, budget and memory
  work as with `$invoke()`, and with `stream = TRUE` the plan, each step and
  the answer are printed as they happen (`"plan_created"`,
  `"step_started"`, `"step_completed"`, `"answer_started"` and
  `"plan_completed"` events).

#### Routing

- New `RouterAgent` class: it classifies each request and sends it, whole,
  to the one registered agent best suited to it. Unlike `LeadAgent`, it
  never splits the request: its LLM only picks the route.
- Agents are registered with `$register_agents(agents, descriptions = )`.
  Each agent's name is a route label; its description defaults to the
  agent's instruction (its role, for a `ReActAgent`).
- The route is chosen with one structured LLM call, limited to the
  registered names, which also returns a short reason. `$route()` returns
  the decision without running the agent, and `$routing_history` and
  `$last_route()` keep every decision.
- A request no route fits goes to the agent set with `$set_fallback()`, or
  is an error of class `mini007_no_route` when there is none.
- While streaming, `RouterAgent$invoke()` emits `"route_selected"`, then the
  chosen agent's events (tagged with `agent`), then `"router_output"`.

#### ReAct agents

- New `ReActAgent` class: an `Agent` that answers by looping through Think
  (it states what it knows and needs next), Act (it calls its tools) and
  Observe (it reads the results) until it can answer without a tool.
  Tools are passed to `ReActAgent$new(tools = )` or `$register_tools()`.
- `$trace` holds the steps of the last run as a data frame (`step`, `type`,
  `tool`, `content`, `is_error`), and `$print_trace()` prints them.
- `max_steps` (default 10) caps the tool-using steps in one run: further
  tool calls are refused and the LLM is asked to answer with what it has; if
  it keeps calling tools, the run stops with an error of class
  `mini007_react_step_limit`.
- A `ReActAgent` keeps everything an `Agent` does (budget, memory,
  streaming, cloning) and can be registered with a `LeadAgent` or used as a
  `Workflow` station.

#### Learning from experience

A new `Memory` class lets agents learn from past tasks, within a session or
across sessions:

- `LeadAgent$set_validation(criteria, threshold, max_reassign)` judges every
  delegated step from 0 to 1. A step scoring below `threshold` is handed to
  the next best agent, up to `max_reassign` times, and the best-scoring
  attempt is kept, and `$plan` is updated so that re-running the same prompt
  starts with the agent that did best. Each step in `agents_interaction`
  gains `score`, `feedback`, `valid` and `attempts`. While streaming, this emits
  `"task_validated"` and `"task_reassigned"` events.
- `$set_memory(Memory$new(path = ...))` on a `LeadAgent` records every judged
  step as an outcome and distills a short lesson from it, in the same LLM call
  as the judging. Each agent's track record (`$agent_track_record()`) is shown
  to the LLM when it chooses an agent for a subtask, and the lessons most
  relevant to a subtask are added to the prompt of the agent it is delegated
  to.
- HITL decisions are recorded as outcomes too, and an HITL edit is distilled
  into a lesson.
- On a plain `Agent`, `$set_memory()` adds the relevant lessons in front of
  each `$invoke()` prompt, and `$learn(validation)` stores a lesson from a
  `$validate_response()` result.
- Lessons are retrieved by keyword relevance (BM25) with no new dependency;
  `Memory$new(search_fn = )` plugs in another retriever. A `Memory` with a
  `path` is saved as JSON after every change and reloaded on creation.
- `$clone_agent()` keeps sharing the original agent's memory.

#### Custom model prices

- New `set_prices()`, `get_prices()` and `clear_prices()` register a model's
  price (USD per million tokens) for the session. ellmer returns a cost of
  `NA` for models missing from its price table (eg. models newer than the
  installed ellmer); agents now compute their cost, and enforce their budget,
  from the registered price instead. Registered prices also override
  ellmer's.
- New `llm_cost()` returns the cost of an ellmer chat, using the registered
  prices when there is one for its model.
- An agent with a budget no longer fails on its second `$invoke()` with
  "missing value where TRUE/FALSE needed" when the cost of its model is
  unknown: it warns once that the budget cannot be enforced.

#### Minor fixes

- The `LeadAgent` agent-matching step now restores the lead agent's system
  prompt even when the LLM returns an invalid agent ID, and that error now
  shows the ID it received.
- `jsonlite`, already used to export and load message histories, is now
  declared in `Imports`.

#### Streaming

`Agent$invoke()`, `Workflow$run()` / `$resume()`, `WorkflowAgent$invoke()`
and `LeadAgent$invoke()` / `$resume()` gain `stream = FALSE` and
`on_event = NULL` arguments, so you can follow their progress while they
run instead of waiting for the final answer:

- `stream = TRUE` prints an Agent's tokens to the console as they are
  generated. Supplying an `on_event` callback (which implies streaming)
  delivers every unit of progress as a `mini007_event` - a list with a `type`
  discriminator (`"text_delta"`, `"tool_call"`, `"tool_result"`,
  `"station_started"`, `"station_completed"`, `"station_retry"`,
  `"hitl_request"`, `"workflow_output"`, `"task_started"`, `"lead_output"`,
  ...), the emitting `source`, a `text` payload and a `data` list.
  See `?mini007_event`.
- Streaming returns the same final text as the non-streaming call (as a
  plain character string). With `stream = TRUE` and no callback,
  `Agent$invoke()` returns it invisibly since it was already printed.
- Events from nested components flow to the outermost callback, tagged with
  where they happened (`station`/`step` in a Workflow, `task`/`agent` in a
  LeadAgent), so one callback on a `LeadAgent` sees the tokens of an Agent
  running inside a Workflow registered via `$as_agent()`.
- Raising an error inside `on_event` cancels the run with a
  `mini007_stream_cancelled` condition; Workflow retries and fallbacks never
  swallow it, and the Agent's message history and cost stay in sync with
  what the LLM produced before the cancellation.
- Stations in a parallel group run in `mirai` daemons and emit only
  start/completion events; the callback is never sent to a daemon.
- Agent-like objects whose `invoke()` takes a single argument keep working
  inside a streamed Workflow or LeadAgent; they just don't stream tokens.

# mini007 0.5.0

#### Bugfix: clearer errors on LLM/tool failures instead of an opaque crash

Two related failures previously surfaced as a cryptic internal error -
`Error in vapply(): ! values must be length 1, but FUN(X[[1]]) result is
length 0` - deep inside `Agent$invoke()`'s message-sync internals, with no
indication of what actually went wrong:

- **The LLM provider itself is unreachable** (network issue, invalid API
  key, provider outage, timeout). `$invoke()` (and every other direct LLM
  call inside `Agent` and `LeadAgent`) now catches the raw provider error and
  raises a clear, actionable message explaining the likely cause, while still
  preserving the original error for debugging.
- **A registered tool call fails** (e.g. the API a tool wraps - like a
  weather service - is down). `ellmer` records this as a result with an
  empty value and an error attached; mini007 was feeding that empty value
  straight into `sprintf()`, which silently produced a zero-length string and
  crashed the vapply() call that assembles message history. `$invoke()` now
  survives this and records the actual tool error (e.g. `"ERROR: connection
  refused: weather API is down"`) in the conversation history instead of
  crashing.

#### Non-blocking Human-In-The-Loop: pause and resume

HITL no longer requires a blocking `readline()` prompt inside an interactive
console. `$set_hitl()` on both `Workflow` and `LeadAgent` gains a `mode`
argument:

- `mode = "console"` (default) — unchanged: blocks on `readline()` exactly as
  before.
- `mode = "pause"` — `$run()` / `$invoke()` return immediately with a
  `mini007_pending` object describing the paused step instead of blocking.
  Inspect it, then call the new `$resume(request_id, action, value)` method
  (`action` is one of `"continue"`, `"edit"`, `"abort"`) to continue
  execution from that point.

This makes HITL usable outside an interactive console - e.g. from a Shiny
app, a Plumber endpoint, or any batch job that needs to persist a paused
run and resume it later.

**New:**
- `Workflow$resume()` / `LeadAgent$resume()`
- `is_pending()` — check whether a value is a paused `mini007_pending` object

**Changed:**
- `Workflow$set_hitl()` / `LeadAgent$set_hitl()` gain a `mode` argument
  (`"console"` default, `"pause"`)

#### Parallel Station Execution for Workflows

Major feature addition enabling 2-4x speedup for independent processing units.

**New Methods:**
- `$set_daemons(n)` — Configure `n` parallel worker processes using `mirai` package
- `$add_parallel_group(from, stations, to, merge_fn)` — Define stations to execute concurrently
  - `from`: predecessor station
  - `stations`: vector of station names to run in parallel
  - `to`: optional successor station (receives merged results)
  - `merge_fn`: custom function to combine parallel results (default: newline concatenation)

**Enhanced Methods:**
- `$visualize()` — Now displays parallel routes in **red with ∥ symbol** to distinguish from sequential routes

**Use Cases:**
- Multi-agent analysis (e.g., technical, business, UX perspectives in parallel)
- Parallel tool calling and independent data transformations
- Ensemble model voting and comparison
- Significant latency reduction for embarrassingly parallel workflows

**Performance:**
- 3 parallel agents: ~3x faster than sequential execution
- Compatible with existing caching, retry, fallback, and HITL features
- Full integration with `Agent` and `WorkflowAgent` handlers

**Documentation:**
- Comprehensive parallel stations section in `workflow.qmd` with working example
- Real-world example in `example_real_llm.R` demonstrating 3 parallel agents analyzing "AI in Healthcare"
- Updated README.Rmd with parallel execution overview

**Technical Details:**
- Built on `mirai` package for reliable async execution
- Each parallel station inherits retry/fallback configuration
- Parallel results automatically cached with same mechanism as sequential stations
- Graceful daemon cleanup and reinitialization

- Adding the `per-station retry` features to the `Workflow` class
- Adding the `fallback handlers` to the `Workflow` class


# mini007 0.4.0
#### Implementing the `Workflow` class which allows one to have full control over a `workflow` of agents
#### Adding new methods:
- `share_context_with()`

# mini007 0.3.0
#### Adding new methods to work with `tools`: 
- `register_tools()`
- `list_tools()`
- `remove_tools()`
- `clear_tools()`
- `generate_and_register_tool()` 

#### Adding the `agents_dialog()` methods that allows 2 agents to interact with each other in order to come up with a better outcome. 



# mini007 0.2.2

- Fixing syncing issues between `mini007` and `ellmer`

Adding the following new methods: 
- `validate_response()`
- `clone_agent()`



### Deletion

- Deleting the `visualize_plan()` method as the `DiagrammeR` package has many dependencies. 
- Deleting the `add_message` method for compatibility with `ellmer` `Turns`

### Dependency
- Adding `ellmer` as an `import` dependency.

# mini007 0.2.1

- Fixing bug in the `generate_execute_r_code()` method. 

# mini007 0.2.0

- Setting `messages` as an `active` `R6` field. It is now possible to modify the `messages` that will be used by the `LLM` object through a `list` object. The `list` object will be automatically converted to the corresponding `ellmer` `Turns`. 

Adding the following new methods: 
- `keep_last_n_messages()`
- `update_instruction()`
- `clear_and_summarise_messages()`
- `judge_and_choose_best_response()`
- `set_budget()`
- `export_messages_history()` and `load_messages_history()`
- `reset_conversation_history()`
- `add_message()`
- `generate_execute_r_code()`
- `visualize_plan()`
- `set_budget_policy()`

Adding the following new parameters: 
- Adding the `force_regenerate_plan` boolean parameter to the `invoke` method of the `LeadAgent`, this will allow taking into account if the `LeadAgent` has already generated a plan or not. If a plan is detected, no need to generate the plan from scratch, except if the user set the `force_generate_plan` to `TRUE`.

Deleting the following method:
- `delegate_prompt()`, not needed anymore as the `generate_plan()` method has the same behavior. 

# mini007 0.1.0

* Initial CRAN submission.
