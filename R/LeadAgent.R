#' LeadAgent: A Multi-Agent Orchestration Coordinator
#'
#' @description
#' `LeadAgent` extends `Agent` to coordinate a group of specialized agents.
#' It decomposes complex prompts into subtasks using LLMs and assigns each subtask to the most suitable registered agent.
#' The lead agent handles response chaining, where each agent can consider prior results.
#'
#' @details
#' This class builds intelligent multi-agent workflows by delegating sub-tasks using `delegate_prompt()`,
#' executing them with `invoke()`, and storing the results in the `agents_interaction` list.
#' @importFrom DiagrammeR grViz
#' @importFrom mirai mirai daemons
#' @export
LeadAgent <- R6::R6Class(
  classname = "LeadAgent",
  inherit = Agent,

  public = list(

    #' @field agents A named list of registered sub-agents (by UUID).
    agents = list(),
    #' @field agents_interaction A list of delegated task history with agent IDs, prompts, and responses.
    agents_interaction = list(),
    #' @field plan A list containing the most recently generated task plan.
    plan = list(),
    #' @field hitl_steps The steps where the workflow should be stopped in order to allow for a human interaction
    hitl_steps = NULL,
    #' @field hitl_mode Either `"console"` (blocking \code{readline()} prompt,
    #'   the default) or `"pause"` (non-blocking: \code{$invoke()} returns a
    #'   `mini007_pending` object instead of blocking). Set via
    #'   \code{$set_hitl()}.
    hitl_mode = "console",
    #'@field prompt_for_plan The prompt used to generate the plan.
    prompt_for_plan = NULL,
    #'@field agents_for_plan The agents used for the plan
    agents_for_plan = NULL,
    #' @field dialog_history A list storing the history of agent dialogs
    dialog_history = list(),
    #' @field broadcast_history A list storing the history of broadcast interactions
    broadcast_history = list(),
    #' @field n_daemons Number of parallel daemons used for parallel broadcast. Set via \code{$set_daemons()}.
    n_daemons = NULL,
    #' @field validation The validation settings (`criteria`, `threshold`,
    #'   `max_reassign`) set via \code{$set_validation()}, or `NULL`.
    validation = NULL,

    #' @description
    #' Initializes the LeadAgent with a built-in task-decomposition prompt.
    #' @param name A short name for the coordinator (e.g. `"lead"`).
    #' @param llm_object The LLM object generate by ellmer (eg. output of ellmer::chat_openai)
    #' @param budget Budget in US$ for the lead's own LLM calls (planning,
    #'   matching agents to tasks, judging and synthesising), as in [Agent].
    #'   Each registered agent keeps its own budget.
    #' @examples
    #'
    #'   # An API KEY is required in order to invoke the agents
    #'   openai_4_1_mini <- ellmer::chat(
    #'     name = "openai/gpt-4.1-mini",
    #'     api_key = Sys.getenv("OPENAI_API_KEY"),
    #'     echo = "none"
    #'   )
    #'
    #'  lead_agent <- LeadAgent$new(
    #'   name = "Leader",
    #'   llm_object = openai_4_1_mini
    #'  )
    #'
    #'
    initialize = function(name, llm_object, budget = NA) {

      system_prompt <- lead_planning_prompt

      super$initialize(name = name, instruction = system_prompt, llm_object = llm_object,
                       budget = budget)
      self$n_daemons <- 0L

    },

    #' @description
    #' Clear out the registered Agents
    #' @examples
    #'   # An API KEY is required in order to invoke the agents
    #'   openai_4_1_mini <- ellmer::chat(
    #'     name = "openai/gpt-4.1-mini",
    #'     api_key = Sys.getenv("OPENAI_API_KEY"),
    #'     echo = "none"
    #'   )
    #'  researcher <- Agent$new(
    #'    name = "researcher",
    #'    instruction = paste0(
    #'    "You are a research assistant. ",
    #'    "Your job is to answer factual questions with detailed and accurate information. ",
    #'    "Do not answer with more than 2 lines"
    #'    ),
    #'    llm_object = openai_4_1_mini
    #'  )
    #'
    #'  summarizer <- Agent$new(
    #'    name = "summarizer",
    #'    instruction = paste0(
    #'    "You are an agent designed to summarise ",
    #'    "a given text into 3 distinct bullet points."
    #'    ),
    #'    llm_object = openai_4_1_mini
    #'  )
    #'
    #'  translator <- Agent$new(
    #'    name = "translator",
    #'    instruction = "Your role is to translate a text from English to German",
    #'    llm_object = openai_4_1_mini
    #'  )
    #'  lead_agent <- LeadAgent$new(
    #'   name = "Leader",
    #'   llm_object = openai_4_1_mini
    #'  )
    #'
    #'  lead_agent$register_agents(c(researcher, summarizer, translator))
    #'
    #'  lead_agent$agents
    #'
    #'  lead_agent$clear_agents()
    #'
    #'  lead_agent$agents
    #'

    clear_agents = function() {
      self$agents <- list()
    },

    #' @description
    #' Remove registered agents by IDs
    #' @param agent_ids The Agent ID to remove from the registered Agents
    #' @examples
    #'   # An API KEY is required in order to invoke the agents
    #'   openai_4_1_mini <- ellmer::chat(
    #'     name = "openai/gpt-4.1-mini",
    #'     api_key = Sys.getenv("OPENAI_API_KEY"),
    #'     echo = "none"
    #'   )
    #'  researcher <- Agent$new(
    #'    name = "researcher",
    #'    instruction = paste0(
    #'    "You are a research assistant. ",
    #'    "Your job is to answer factual questions with detailed and accurate information. ",
    #'    "Do not answer with more than 2 lines"
    #'    ),
    #'    llm_object = openai_4_1_mini
    #'  )
    #'
    #'  summarizer <- Agent$new(
    #'    name = "summarizer",
    #'    instruction = "You are agent designed to summarise a given text into 3 distinct bullet points.",
    #'    llm_object = openai_4_1_mini
    #'  )
    #'
    #'  translator <- Agent$new(
    #'    name = "translator",
    #'    instruction = "Your role is to translate a text from English to German",
    #'    llm_object = openai_4_1_mini
    #'  )
    #'
    #'
    #'  lead_agent <- LeadAgent$new(
    #'   name = "Leader",
    #'   llm_object = openai_4_1_mini
    #'  )
    #'
    #'  lead_agent$register_agents(c(researcher, summarizer, translator))
    #'
    #'  lead_agent$agents
    #'
    #'  # deleting the translator agent
    #'
    #'  id_translator_agent <- translator$agent_id
    #'
    #'  lead_agent$remove_agents(id_translator_agent)
    #'
    #'  lead_agent$agents
    #'
    remove_agents = function(agent_ids) {

      checkmate::assert_character(agent_ids, any.missing = FALSE)
      self$agents <- Filter(function(a) !(a$agent_id %in% agent_ids), self$agents)

    },

    #' @description
    #' Register one or more agents for delegation.
    #' @param agents A vector of `Agent` objects to register.
    #' @examples
    #'   # An API KEY is required in order to invoke the agents
    #'   openai_4_1_mini <- ellmer::chat(
    #'     name = "openai/gpt-4.1-mini",
    #'     api_key = Sys.getenv("OPENAI_API_KEY"),
    #'     echo = "none"
    #'   )
    #'  researcher <- Agent$new(
    #'    name = "researcher",
    #'    instruction = paste0(
    #'    "You are a research assistant. ",
    #'    "Your job is to answer factual questions with detailed and accurate information. ",
    #'    "Do not answer with more than 2 lines"
    #'    ),
    #'    llm_object = openai_4_1_mini
    #'  )
    #'
    #'  summarizer <- Agent$new(
    #'    name = "summarizer",
    #'    instruction = "You are agent designed to summarise a given text into 3 distinct bullet points.",
    #'    llm_object = openai_4_1_mini
    #'  )
    #'
    #'  translator <- Agent$new(
    #'    name = "translator",
    #'    instruction = "Your role is to translate a text from English to German",
    #'    llm_object = openai_4_1_mini
    #'  )
    #'
    #'  lead_agent <- LeadAgent$new(
    #'   name = "Leader",
    #'   llm_object = openai_4_1_mini
    #'  )
    #'
    #'  lead_agent$register_agents(c(researcher, summarizer, translator))
    #'
    #'  lead_agent$agents
    register_agents = function(agents) {

      length_agents <- length(self$agents)

      for (i in seq_along(agents)) {
        agent <- agents[[i]]
        self$agents[[length_agents + i]] <- agent
      }

      cli::cli_alert_success("Agent(s) successfully registered.")

      return(invisible(NULL))

    },

    #' @description
    #' Draws the plan of the LeadAgent: the request, then one card per step,
    #' in the order the steps run. Each card shows the agent, its model and
    #' the subtask it receives (hover a card to read the whole subtask). The
    #' response of each step is handed to the next one, and the response of
    #' the last step is the answer. Steps a human reviews (see
    #' \code{$set_hitl()}) are outlined in amber.
    #' @param direction `[character(1)]` `"LR"` (left to right, the default)
    #'   or `"TB"` (top to bottom).
    #' @return A `DiagrammeR` `grViz` htmlwidget.
    #' @examples \dontrun{
    #'  lead_agent$generate_plan("Write a short history of Timgad, then translate it into French")
    #'  lead_agent$visualize_plan()
    #' }
    visualize_plan = function(direction = c("LR", "TB")) {

      direction <- match.arg(direction)
      plan <- self$plan

      if (length(plan) == 0) {
        cli::cli_abort("No plan found, generate one first")
      }

      DiagrammeR::grViz(
        plan_dot(plan, self$name, self$prompt_for_plan, self$hitl_steps, direction),
        allow_subst = FALSE
      )
    },

    #' @description
    #' Executes the full prompt pipeline: decomposition → delegation → invocation.
    #'
    #' With \code{stream = TRUE} (or an `on_event` callback), progress is
    #' delivered as `mini007_event` objects: the plan, the start/completion of
    #' every delegated task, HITL requests, the final output, and the token
    #' deltas of every delegated Agent (see \code{\link{mini007_event}}). The
    #' lead agent's own planning calls are not streamed.
    #' @param prompt The complex user instruction to process.
    #' @param force_regenerate_plan If TRUE, regenerate a plan even if one exists,
    #' defaults to FALSE.
    #' @param stream `[logical(1)]` Whether to stream progress. Without
    #'   `on_event`, Agent token deltas are printed to the console.
    #' @param on_event `[function | NULL]` Callback receiving each
    #'   `mini007_event`. Supplying it implies \code{stream = TRUE}. Raising an
    #'   error inside it cancels the run.
    #' @return The final response (from the last agent in the sequence).
    #' @examples \dontrun{
    #'  # An API KEY is required in order to invoke the agents
    #'   openai_4_1_mini <- ellmer::chat(
    #'     name = "openai/gpt-4.1-mini",
    #'     api_key = Sys.getenv("OPENAI_API_KEY"),
    #'     echo = "none"
    #'   )
    #'  researcher <- Agent$new(
    #'    name = "researcher",
    #'    instruction = paste0(
    #'    "You are a research assistant. ",
    #'    "Your job is to answer factual questions with detailed ",
    #'    "and accurate information. Do not answer with more than 2 lines"
    #'    ),
    #'    llm_object = openai_4_1_mini
    #'  )
    #'
    #'  summarizer <- Agent$new(
    #'    name = "summarizer",
    #'    instruction = "You are agent designed to summarise a given text into 3 distinct bullet points.",
    #'    llm_object = openai_4_1_mini
    #'  )
    #'
    #'  translator <- Agent$new(
    #'    name = "translator",
    #'    instruction = "Your role is to translate a text from English to German",
    #'    llm_object = openai_4_1_mini
    #'  )
    #'
    #'  lead_agent <- LeadAgent$new(
    #'   name = "Leader",
    #'   llm_object = openai_4_1_mini
    #'  )
    #'
    #'  lead_agent$register_agents(c(researcher, summarizer, translator))
    #'
    #'  lead_agent$invoke(
    #'  paste0(
    #'   "Describe the economic situation in Algeria in 3 sentences. ",
    #'   "Answer in German"
    #'   )
    #'  )
    #' }

    invoke = function(prompt, force_regenerate_plan = FALSE,
                      stream = FALSE, on_event = NULL) {

      checkmate::assert_character(prompt)
      checkmate::assert_flag(force_regenerate_plan)
      on_event <- resolve_on_event(stream, on_event)

      if (length(self$agents) == 0) {

        err_msg <- paste0(
          "No Agent has been assigned yet to the LeadAgent. ",
          "Use the `registre_agents` methods to assign Agents"
        )

        cli::cli_abort(err_msg)
      }

      on.exit(private$.update_cost(), add = TRUE)

      prompt_invoke_same_as_plan <- FALSE


      if (!is.null(self$prompt_for_plan) && self$prompt_for_plan == prompt) {
        prompt_invoke_same_as_plan <- TRUE
      }

      current_agents <- lapply(self$agents, function(x) {x$name})
      current_agents <- unlist(current_agents)

      same_agents_used <- all(sort(self$agents_for_plan) == sort(current_agents))

      if (is.null(self$agents_for_plan) || !same_agents_used) {
        prompt_invoke_same_as_plan <- FALSE
      }

      reuse_plan <- prompt_invoke_same_as_plan && length(self$plan) > 0 &&
        !force_regenerate_plan

      if (!reuse_plan) {
        cli::cli_h2("Generating new plan")
        prompts_res <- self$generate_plan(prompt)
      } else {
        cli::cli_h2("Using existing plan")
        prompts_res <- self$plan
      }

      emit_event(on_event, new_event(
        "plan_created", self$name, plan = prompts_res, reused = reuse_plan
      ))

      for (i in seq_along(prompts_res)) {
        prompts_res[[i]]$response <- NA
      }

      self$agents_interaction <- prompts_res

      private$.run_steps(1L, on_event = on_event)
    },

    # -- resume ------------------------------------------------------------

    #' @description Resume a `LeadAgent` paused at an HITL step.
    #'
    #' Only relevant when \code{hitl_mode = "pause"} (see \code{$set_hitl()}).
    #' \code{$invoke()} returns a `mini007_pending` object when it reaches a
    #' paused HITL step; call \code{$resume()} with that object's
    #' `request_id` and a chosen `action` to continue delegation from that
    #' point.
    #'
    #' @param request_id `[character(1)]` The `request_id` from the
    #'   `mini007_pending` object returned by \code{$invoke()}.
    #' @param action `[character(1)]` One of `"continue"` (use the proposed
    #'   response as-is), `"edit"` (replace it with `value`), or `"abort"`
    #'   (raise an error, stopping delegation).
    #' @param value `[character(1) | NULL]` Required when
    #'   \code{action = "edit"}: the replacement response.
    #' @param stream `[logical(1)]` Whether to stream the remaining steps
    #'   (see \code{$invoke()}).
    #' @param on_event `[function | NULL]` Callback receiving each
    #'   `mini007_event`. Supplying it implies \code{stream = TRUE}.
    #'
    #' @return `[character(1)]` The final response, or another
    #'   `mini007_pending` object if a further HITL step is reached.
    resume = function(request_id, action = c("continue", "edit", "abort"), value = NULL,
                      stream = FALSE, on_event = NULL) {
      checkmate::assert_string(request_id)
      action <- match.arg(action)
      if (identical(action, "edit")) checkmate::assert_string(value)
      on_event <- resolve_on_event(stream, on_event)

      pending <- private$.pending[[request_id]]
      if (is.null(pending)) {
        cli::cli_abort(
          "No pending HITL request found with id {.val {request_id}} on LeadAgent {.val {self$name}}."
        )
      }
      private$.pending[[request_id]] <- NULL
      on.exit(private$.update_cost(), add = TRUE)

      step_index <- pending$step
      step <- self$agents_interaction[[step_index]]

      private$.remember_hitl(step, action, edited_response = value)

      if (identical(action, "abort")) {
        cli::cli_alert_danger("Workflow manually stopped at step {step_index}.")
        cli::cli_abort("HITL: Execution stopped by user.")
      } else if (identical(action, "edit")) {
        step$response <- value
        step$edited_by_hitl <- TRUE
        cli::cli_alert_success("Response updated.")
      } else {
        cli::cli_alert_success("Continuing with original response.")
      }
      self$agents_interaction[[step_index]] <- step

      private$.run_steps(step_index + 1L, on_event = on_event)
    },

    #' @description
    #' Generates a task execution plan without executing the subtasks.
    #' It returns a structured list containing the subtask, the selected agent, and metadata.
    #' @param prompt A complex instruction to be broken into subtasks.
    #' @return A list of lists containing agent_id, agent_name, model_name, model_provider, and the assigned prompt.
    #' @examples \dontrun{
    #'  # An API KEY is required in order to invoke the agents
    #'   openai_4_1_mini <- ellmer::chat(
    #'     name = "openai/gpt-4.1-mini",
    #'     api_key = Sys.getenv("OPENAI_API_KEY"),
    #'     echo = "none"
    #'   )
    #'  researcher <- Agent$new(
    #'    name = "researcher",
    #'    instruction = paste0(
    #'    "You are a research assistant. Your job is to answer factual questions ",
    #'    "with detailed and accurate information. Do not answer with more than 2 lines"
    #'    ),
    #'    llm_object = openai_4_1_mini
    #'  )
    #'
    #'  summarizer <- Agent$new(
    #'    name = "summarizer",
    #'    instruction = "You are agent designed to summarise a given text into 3 distinct bullet points.",
    #'    llm_object = openai_4_1_mini
    #'  )
    #'
    #'  translator <- Agent$new(
    #'    name = "translator",
    #'    instruction = "Your role is to translate a text from English to German",
    #'    llm_object = openai_4_1_mini
    #'  )
    #'
    #'  lead_agent <- LeadAgent$new(
    #'   name = "Leader",
    #'   llm_object = openai_4_1_mini
    #'  )
    #'
    #'  lead_agent$register_agents(c(researcher, summarizer, translator))
    #'
    #'  lead_agent$generate_plan(
    #'  paste0(
    #'   "Describe the economic situation in Algeria in 3 sentences. ",
    #'   "Answer in German"
    #'   )
    #'  )
    #' }
    generate_plan = function(prompt) {

      if (length(self$agents) == 0) {
        cli::cli_abort("No agents registered. Use `register_agents()` to add sub-agents before generating a plan.")
      }

      private$.lead_budget_check()
      on.exit(private$.update_cost(), add = TRUE)

      subtasks <- private$.analyze_prompt(prompt)

      plan <- lapply(subtasks, function(task) {
        agent_id <- private$.match_agent_to_task(task)

        idx <- which(sapply(self$agents, function(agent) agent$agent_id == agent_id))
        selected_agent <- self$agents[[idx]]

        list(
          agent_id = agent_id,
          agent_name = selected_agent$name,
          model_provider = selected_agent$model_provider,
          model_name = selected_agent$model_name,
          prompt = task
        )
      })

      cli::cli_alert_success("Plan successfully generated.")

      self$plan <- plan

      self$prompt_for_plan <- prompt

      agents_names <- lapply(self$agents, function(x) {x$name})

      agents_names <- unlist(agents_names)

      self$agents_for_plan <- agents_names

      return(plan)
    },

    #' @description
    #' Configure parallel execution daemons for parallel broadcast using mirai.
    #' The daemons belong to the R session and are shared with every
    #' `Workflow` and `LeadAgent`; the last call sets the pool's size.
    #' @param n `[integerish(1)]` Number of daemon processes (default `0`). Use `0` to shut down daemons.
    #' @return Invisibly returns `self`.
    #' @examples \dontrun{
    #' openai_4_1_mini <- ellmer::chat(
    #'   name = "openai/gpt-4.1-mini",
    #'   api_key = Sys.getenv("OPENAI_API_KEY"),
    #'   echo = "none"
    #' )
    #' lead_agent <- LeadAgent$new(name = "Leader", llm_object = openai_4_1_mini)
    #' lead_agent$set_daemons(4)
    #' }
    set_daemons = function(n = 0L) {
      checkmate::assert_integerish(n, lower = 0L, len = 1L, any.missing = FALSE)
      n <- as.integer(n)

      before <- running_daemons()
      configure_daemons(n)
      self$n_daemons <- n
      if (n == 0L) {
        if (before > 0L) cli::cli_alert_success("Parallel daemons shut down.")
      } else if (before == 0L) {
        cli::cli_alert_success("Parallel daemons initialized: {n} worker(s).")
      } else if (before != n) {
        cli::cli_alert_success("Parallel daemons resized to {n} worker(s).")
      }

      invisible(self)
    },

    #' @description
    #' Broadcasts a prompt to all registered agents and collects their responses.
    #' This does not affect the main agent orchestration logic or history.
    #' @param prompt A user prompt to send to all agents.
    #' @param parallel `[logical(1)]` When `TRUE`, agents are invoked concurrently via mirai daemons.
    #'   Requires `$set_daemons(n > 0)` to be called first. Default `FALSE`.
    #' @param synthesize `[logical(1)]` When `TRUE`, returns a single character string summarising
    #'   each agent's response in the form "agent_name answered with ...". Default `FALSE`.
    #' @return A list of responses from all agents, or a single character string when `synthesize = TRUE`.
    #' @examples \dontrun{
    #'  # An API KEY is required in order to invoke the agents
    #' openai_4_1_mini <- ellmer::chat(
    #'     name = "openai/gpt-4.1-mini",
    #'     api_key = Sys.getenv("OPENAI_API_KEY"),
    #'     echo = "none"
    #'   )
    #' openai_4_1 <- ellmer::chat(
    #'   name = "openai/gpt-4.1",
    #'   api_key = Sys.getenv("OPENAI_API_KEY"),
    #'   echo = "none"
    #' )
    #'
    #' openai_4_1_agent <- Agent$new(
    #'   name = "openai_4_1_agent",
    #'   instruction = "You are an AI assistant. Answer in 1 sentence max.",
    #'   llm_object = openai_4_1
    #' )
    #'
    #' openai_4_1_nano <- ellmer::chat(
    #'   name = "openai/gpt-4.1-nano",
    #'   api_key = Sys.getenv("OPENAI_API_KEY"),
    #'   echo = "none"
    #' )
    #'
    #' openai_4_1_nano_agent <- Agent$new(
    #'   name = "openai_4_1_nano_agent",
    #'   instruction = "You are an AI assistant. Answer in 1 sentence max.",
    #'   llm_object = openai_4_1_nano
    #'   )
    #'
    #'  lead_agent <- LeadAgent$new(
    #'   name = "Leader",
    #'   llm_object = openai_4_1_mini
    #'  )
    #'
    #' lead_agent$register_agents(c(openai_4_1_agent, openai_4_1_nano_agent))
    #' lead_agent$broadcast(
    #'   prompt = paste0(
    #'     "If I were Algerian, which song would I like to sing ",
    #'     "when running under the rain? how about a flower?"
    #'   )
    #'   )
    #' }
    broadcast = function(prompt, parallel = FALSE, synthesize = FALSE) {
      checkmate::assert_string(prompt)
      checkmate::assert_flag(parallel)
      checkmate::assert_flag(synthesize)

      if (length(self$agents) == 0) {
        cli::cli_abort("No agents have been registered. Use `register_agents()` first.")
      }

      if (parallel) {
        if (self$n_daemons == 0L) {
          cli::cli_abort(
            "Parallel broadcast requires daemons. Call {.fn set_daemons} with {.arg n > 0} first."
          )
        }

        cli::cli_alert_info(
          "Broadcasting to {length(self$agents)} agent{?s} in parallel..."
        )

        # Each daemon works on a copy of its agent; collect_parallel() copies
        # the agent's conversation and cost back, and fails on any error.
        tasks <- lapply(self$agents, function(agent) {
          parallel_task(agent, function(agent) agent$invoke(prompt))
        })
        names(tasks) <- vapply(self$agents, function(agent) agent$name, character(1))

        raw_results <- tryCatch(
          unname(collect_parallel(tasks, self$agents, what = "agent")),
          error = function(e) {
            cli::cli_alert_danger("Parallel broadcast failed: {conditionMessage(e)}")
            stop(e)
          }
        )

        responses <- lapply(seq_along(self$agents), function(i) {
          agent <- self$agents[[i]]
          list(
            agent_id       = agent$agent_id,
            agent_name     = agent$name,
            model_provider = agent$model_provider,
            model_name     = agent$model_name,
            response       = raw_results[[i]]
          )
        })
      } else {
        responses <- lapply(self$agents, function(agent) {
          response <- agent$invoke(prompt)
          list(
            agent_id       = agent$agent_id,
            agent_name     = agent$name,
            model_provider = agent$model_provider,
            model_name     = agent$model_name,
            response       = response
          )
        })
      }

      self$broadcast_history[[length(self$broadcast_history) + 1]] <- list(
        prompt    = prompt,
        responses = responses
      )

      if (synthesize) {
        return(
          paste(
            "To the main prompt ", prompt,
            paste(
              vapply(responses, function(r) {
                paste0(r$agent_name, " answered with ", r$response)
              }, character(1)),
              collapse = "\n"
            )
          )
        )
      }

      return(responses)
    },

    #' @description
    #' Set Human In The Loop (HITL) interaction at determined steps within the workflow.
    #' With \code{mode = "console"} (default) a paused step blocks on
    #' \code{readline()}, unchanged from previous behavior. With
    #' \code{mode = "pause"}, \code{$invoke()} instead returns a
    #' `mini007_pending` object describing the paused step; call
    #' \code{$resume()} with the chosen action to continue delegation. This
    #' allows HITL to work outside an interactive console.
    #' @param steps At which steps the Human In The Loop is required?
    #' @param mode `[character(1)]` `"console"` (default) or `"pause"`.
    #' @return A list of responses from all agents.
    #' @examples \dontrun{
    #'  # An API KEY is required in order to invoke the agents
    #'   openai_4_1_mini <- ellmer::chat(
    #'     name = "openai/gpt-4.1-mini",
    #'     api_key = Sys.getenv("OPENAI_API_KEY"),
    #'     echo = "none"
    #'   )
    #'  researcher <- Agent$new(
    #'    name = "researcher",
    #'    instruction = paste0(
    #'     "You are a research assistant. ",
    #'     "Your job is to answer factual questions with detailed and accurate information. ",
    #'     "Do not answer with more than 2 lines"
    #'    ),
    #'    llm_object = openai_4_1_mini
    #'  )
    #'
    #'  summarizer <- Agent$new(
    #'    name = "summarizer",
    #'    instruction = paste0(
    #'    "You are agent designed to summarise a give text ",
    #'    "into 3 distinct bullet points."
    #'    ),
    #'    llm_object = openai_4_1_mini
    #'  )
    #'
    #'  translator <- Agent$new(
    #'    name = "translator",
    #'    instruction = "Your role is to translate a text from English to German",
    #'    llm_object = openai_4_1_mini
    #'  )
    #'
    #'  lead_agent <- LeadAgent$new(
    #'   name = "Leader",
    #'   llm_object = openai_4_1_mini
    #'  )
    #'
    #'  lead_agent$register_agents(c(researcher, summarizer, translator))
    #'
    #'  # setting a human in the loop in step 2
    #'  lead_agent$set_hitl(1)
    #'
    #'  # The execution will stop at step 2 and a human will be able
    #'  # to either accept the answer, modify it or stop the execution of
    #'  # the workflow
    #'
    #'  lead_agent$invoke(
    #'  paste0(
    #'   "Describe the economic situation in Algeria in 3 sentences. ",
    #'   "Answer in German"
    #'   )
    #'  )
    #' }
    set_hitl = function(steps, mode = c("console", "pause")) {
      checkmate::assert_integerish(steps, lower = 1, any.missing = FALSE)
      mode <- match.arg(mode)
      self$hitl_steps <- unique(as.integer(steps))
      self$hitl_mode  <- mode

      steps_chr <- as.character(steps)
      steps_chr <- toString(steps_chr)

      cli::cli_alert_success("HITL successfully set at step(s) {steps_chr} (mode: {mode}).")

    },

    #' @description
    #' Validate every delegated step of \code{$invoke()}. Each response is
    #' scored from 0 to 1 against `criteria` by the lead agent's LLM. A
    #' response scoring below `threshold` is handed to the next best agent,
    #' up to `max_reassign` times, and the best-scoring attempt is kept. The
    #' score, feedback and every attempt are stored in `agents_interaction`,
    #' and when another agent did best, `plan` is updated so that re-running
    #' the same prompt starts with that agent.
    #'
    #' Combined with \code{$set_memory()}, this is how a `LeadAgent` learns:
    #' \itemize{
    #'   \item every judged step is recorded as an outcome, building each
    #'     agent's track record (see \code{$agent_track_record()}), which is
    #'     shown to the LLM when it chooses an agent for a task;
    #'   \item the same judging call distills a short lesson from the step,
    #'     and the lessons most relevant to a task are added to the prompt of
    #'     the agent it is delegated to;
    #'   \item HITL decisions are recorded as outcomes too, and an HITL edit
    #'     is distilled into a lesson.
    #' }
    #' With a `Memory` saved to a file, all of this carries over to the next
    #' session.
    #' @param criteria `[character(1) | NULL]` What a good response looks
    #'   like. `NULL` turns validation off.
    #' @param threshold `[numeric(1)]` Minimum score (0 to 1) for a response
    #'   to pass. Default 0.7.
    #' @param max_reassign `[integerish(1)]` How many times a rejected step can
    #'   be handed to another agent. Default 1. Use 0 to only score responses.
    #' @return Invisibly, `self`.
    #' @examples \dontrun{
    #' openai_4_1_mini <- ellmer::chat(
    #'   name = "openai/gpt-4.1-mini",
    #'   api_key = Sys.getenv("OPENAI_API_KEY"),
    #'   echo = "none"
    #' )
    #' researcher <- Agent$new(
    #'   name = "researcher",
    #'   instruction = "You answer factual questions in at most 2 lines.",
    #'   llm_object = openai_4_1_mini
    #' )
    #' translator <- Agent$new(
    #'   name = "translator",
    #'   instruction = "You translate English text to German.",
    #'   llm_object = openai_4_1_mini
    #' )
    #' lead_agent <- LeadAgent$new(name = "Leader", llm_object = openai_4_1_mini)
    #' lead_agent$register_agents(c(researcher, translator))
    #'
    #' lead_agent$set_memory(Memory$new(path = "team_memory.json"))
    #' lead_agent$set_validation(
    #'   criteria = "Accurate, complete, and in the language the task asks for.",
    #'   threshold = 0.7
    #' )
    #'
    #' lead_agent$invoke("Describe Algeria's economy in 3 sentences, in German.")
    #' lead_agent$agent_track_record()
    #' lead_agent$memory$lessons
    #' }
    set_validation = function(criteria, threshold = 0.7, max_reassign = 1) {
      checkmate::assert_string(criteria, min.chars = 1, null.ok = TRUE)
      checkmate::assert_number(threshold, lower = 0, upper = 1)
      checkmate::assert_int(max_reassign, lower = 0)

      if (is.null(criteria)) {
        self$validation <- NULL
        cli::cli_alert_success("Validation turned off.")
        return(invisible(self))
      }

      self$validation <- list(
        criteria = criteria,
        threshold = threshold,
        max_reassign = as.integer(max_reassign)
      )

      cli::cli_alert_success(
        "Validation set: threshold {threshold}, up to {max_reassign} reassignment{?s} per step."
      )

      invisible(self)
    },

    #' @description
    #' Summarise the recorded outcomes of every registered agent. Requires a
    #' memory (see \code{$set_memory()}).
    #' @return A data frame with columns `agent_name`, `n_tasks`,
    #'   `n_success`, `success_rate` and `mean_score`, one row per registered
    #'   agent.
    agent_track_record = function() {
      if (is.null(self$memory)) {
        cli::cli_abort("No memory attached. Call {.fn set_memory} first.")
      }

      agent_names <- vapply(self$agents, function(agent) agent$name, character(1))
      self$memory$track_record(unique(agent_names))
    },

    #' @description
    #' The Lead Agent send a prompt to its registered agents and choose the best response
    #' from the agents' responses
    #' @param prompt The prompt to send to the registered agents
    #' @return A list of responses from all agents, including the chosen response
    #' @examples \dontrun{
    #' openai_4_1_mini <- ellmer::chat(
    #'   name = "openai/gpt-4.1-mini",
    #'   api_key = Sys.getenv("OPENAI_API_KEY"),
    #'   echo = "none"
    #' )
    #' openai_4_1 <- ellmer::chat(
    #'   name = "openai/gpt-4.1",
    #'   api_key = Sys.getenv("OPENAI_API_KEY"),
    #'   echo = "none"
    #' )
    #'
    #' stylist <- Agent$new(
    #'   name = "stylist",
    #'   instruction = "You are an AI assistant. Answer in 1 sentence max.",
    #'   llm_object = openai_4_1
    #' )
    #'
    #' openai_4_1_nano <- ellmer::chat(
    #'   name = "openai/gpt-4.1-nano",
    #'   api_key = Sys.getenv("OPENAI_API_KEY"),
    #'   echo = "none"
    #' )
    #'
    #' stylist2 <- Agent$new(
    #'   name = "stylist2",
    #'   instruction = "You are an AI assistant. Answer in 1 sentence max.",
    #'   llm_object = openai_4_1_nano
    #' )
    #'
    #' lead_agent <- LeadAgent$new(
    #'   name = "Leader",
    #'   llm_object = openai_4_1_mini
    #' )
    #'
    #' lead_agent$register_agents(c(stylist, stylist2))
    #'
    #' lead_agent$judge_and_choose_best_response("what's the best way to war a kalvin klein shirt?")
    #'
    #' }
    judge_and_choose_best_response = function(prompt) {

      checkmate::assert_string(prompt)

      if (length(self$agents) == 0) {
        cli::cli_abort("No agents registered. Use `register_agents()` first.")
      }

      proposals <- lapply(self$agents, function(agent) {
        resp <- agent$invoke(prompt)
        list(
          agent_id = agent$agent_id,
          agent_name = agent$name,
          response = resp
        )
      })

      responses_summary <- paste(
        vapply(proposals, function(x) {x$response}, character(1)),
        collapse = "\n------------\n"
      )

      judge_prompt <- glue::glue(
        "The following prompt was previously executed: {prompt}. ",
        "We got back the following responses from several agents: ",
        "Each response is separated by a ------------",
        "\nResponses:\n\n",
        "<<<<",
        responses_summary,
        ">>>>",
        "\n",
        "\nChoose the best response according to initial prompt.",
        "\nReturn ONLY the final response text. Nothing else. Do not talk. Just return the best response"
      )

      private$.lead_budget_check()
      on.exit(private$.update_cost(), add = TRUE)
      result <- private$.safe_chat(judge_prompt)

      final_result <- list(
        proposals = proposals,
        chosen_response = result
      )

      return(final_result)

    },

    #' @description
    #' Facilitates a collaborative dialog between two agents to refine a response.
    #' The agents take turns building on each other's responses until they reach
    #' consensus or the maximum iterations are reached. Agents can signal consensus
    #' by starting their response with "CONSENSUS:". If max iterations is reached
    #' without consensus, the lead agent synthesizes a final response.
    #' @param prompt The initial task or question for the agents to discuss.
    #' @param agent_1_id The ID of the first agent to participate in the dialog.
    #' @param agent_2_id The ID of the second agent to participate in the dialog.
    #' @param max_iterations Maximum number of back-and-forth exchanges (default: 5).
    #' @return A list containing the final response, consensus status, and complete dialog history.
    #' @examples \dontrun{
    #' # An API KEY is required in order to invoke the agents
    #' openai_4_1_mini <- ellmer::chat(
    #'   name = "openai/gpt-4.1-mini",
    #'   api_key = Sys.getenv("OPENAI_API_KEY"),
    #'   echo = "none"
    #' )
    #' openai_4_1_nano <- ellmer::chat(
    #'   name = "openai/gpt-4.1-nano",
    #'   api_key = Sys.getenv("OPENAI_API_KEY"),
    #'   echo = "none"
    #' )
    #'
    #' creative_writer <- Agent$new(
    #'   name = "creative_writer",
    #'   instruction = "You are a creative writer. Focus on engaging storytelling.",
    #'   llm_object = openai_4_1_nano
    #' )
    #'
    #' editor <- Agent$new(
    #'   name = "editor",
    #'   instruction = "You are an editor. Focus on clarity and conciseness.",
    #'   llm_object = openai_4_1_mini
    #' )
    #'
    #' lead_agent <- LeadAgent$new(
    #'   name = "Leader",
    #'   llm_object = openai_4_1_mini
    #' )
    #'
    #' lead_agent$register_agents(c(creative_writer, editor))
    #'
    #' result <- lead_agent$agents_dialog(
    #'   prompt = "Write a compelling opening sentence for a sci-fi novel.",
    #'   agent_1_id = creative_writer$agent_id,
    #'   agent_2_id = editor$agent_id,
    #'   max_iterations = 3
    #' )
    #'
    #' # Access the final response
    #' result$final_response
    #'
    #' # View the dialog history
    #' result$dialog_history
    #' }
    agents_dialog = function(prompt, agent_1_id, agent_2_id, max_iterations = 5) {

      checkmate::assert_string(prompt)
      checkmate::assert_string(agent_1_id)
      checkmate::assert_string(agent_2_id)
      checkmate::assert_int(max_iterations, lower = 1)

      if (length(self$agents) == 0) {
        cli::cli_abort("No agents registered. Use `register_agents()` first.")
      }

      if (agent_1_id == agent_2_id) {
        cli::cli_abort("Agent 1 and Agent 2 must be different agents.")
      }

      agent_ids <- vapply(self$agents, function(a) a$agent_id, character(1))

      if (!agent_1_id %in% agent_ids) {
        cli::cli_abort("Agent 1 with ID '{agent_1_id}' not found in registered agents.")
      }

      if (!agent_2_id %in% agent_ids) {
        cli::cli_abort("Agent 2 with ID '{agent_2_id}' not found in registered agents.")
      }

      idx_1 <- which(agent_ids == agent_1_id)
      idx_2 <- which(agent_ids == agent_2_id)

      agent_1 <- self$agents[[idx_1]]
      agent_2 <- self$agents[[idx_2]]

      cli::cli_h2("Starting agent dialog")
      cli::cli_text("Agent 1: {.strong {agent_1$name}}")
      cli::cli_text("Agent 2: {.strong {agent_2$name}}")
      cli::cli_text("Max iterations: {max_iterations}")

      dialog_history <- list()
      current_response <- NULL
      consensus_reached <- FALSE
      final_response <- NULL

      for (i in seq_len(max_iterations)) {

        cli::cli_alert_info("Iteration {i} - {agent_1$name} responding...")

        if (is.null(current_response)) {
          prompt_1 <- prompt
        } else {
          prompt_1 <- paste0(
            "REMEMBER YOUR ROLE: ", agent_1$instruction, "\n\n",
            "You are in a collaborative negotiation to solve this task: ", prompt, "\n\n",
            "The other agent just proposed:\n",
            current_response, "\n\n",
            "CRITICAL: Evaluate their proposal against YOUR specific role, requirements, and constraints described above. ",
            "Does it fully align with YOUR requirements? Does it respect YOUR constraints? ",
            "If there are ANY conflicts with your role, concerns about their approach, or areas where your perspective differs, ",
            "you MUST propose your counterproposal that better addresses YOUR requirements. ",
            "Do NOT simply accept their proposal if it conflicts with your role or constraints. ",
            "Only respond with 'CONSENSUS: ' followed by the final solution if their proposal genuinely ",
            "satisfies BOTH your requirements AND theirs, with no compromises to your constraints. ",
            "Otherwise, continue negotiating."
          )
        }

        response_1 <- agent_1$invoke(prompt_1)

        dialog_history[[length(dialog_history) + 1]] <- list(
          iteration = i,
          agent_id = agent_1$agent_id,
          agent_name = agent_1$name,
          response = response_1
        )

        if (grepl("^CONSENSUS:", response_1, ignore.case = TRUE)) {
          cli::cli_alert_success("Consensus reached by {agent_1$name} at iteration {i}!")
          consensus_reached <- TRUE
          final_response <- sub("^CONSENSUS:\\s*", "", response_1, ignore.case = TRUE)
          break
        }

        current_response <- response_1

        cli::cli_alert_info("Iteration {i} - {agent_2$name} responding...")

        prompt_2 <- paste0(
          "REMEMBER YOUR ROLE: ", agent_2$instruction, "\n\n",
          "You are in a collaborative negotiation to solve this task: ", prompt, "\n\n",
          "The other agent just proposed:\n",
          current_response, "\n\n",
          "CRITICAL: Evaluate their proposal against YOUR specific role, requirements, and constraints described above. ",
          "Does it fully align with YOUR requirements? Does it respect YOUR constraints? ",
          "If there are ANY conflicts with your role, concerns about their approach, or areas where your perspective differs, ",
          "you MUST propose your counterproposal that better addresses YOUR requirements. ",
          "Do NOT simply accept their proposal if it conflicts with your role or constraints. ",
          "Only respond with 'CONSENSUS: ' followed by the final solution if their proposal genuinely ",
          "satisfies BOTH your requirements AND theirs, with no compromises to your constraints. ",
          "Otherwise, continue negotiating."
        )

        response_2 <- agent_2$invoke(prompt_2)

        dialog_history[[length(dialog_history) + 1]] <- list(
          iteration = i,
          agent_id = agent_2$agent_id,
          agent_name = agent_2$name,
          response = response_2
        )

        if (grepl("^CONSENSUS:", response_2, ignore.case = TRUE)) {
          cli::cli_alert_success("Consensus reached by {agent_2$name} at iteration {i}!")
          consensus_reached <- TRUE
          final_response <- sub("^CONSENSUS:\\s*", "", response_2, ignore.case = TRUE)
          break
        }

        current_response <- response_2
      }

      if (!consensus_reached) {
        cli::cli_alert_warning("Max iterations reached without explicit consensus.")
        cli::cli_alert_info("Using lead agent to synthesize final response...")

        history_text <- paste(
          vapply(dialog_history, function(h) {
            paste0("[", h$agent_name, "]: ", h$response)
          }, character(1)),
          collapse = "\n\n"
        )

        synthesis_prompt <- paste0(
          "Original task: ", prompt, "\n\n",
          "Two agents have discussed this task. Here is their conversation:\n\n",
          history_text, "\n\n",
          "Based on their discussion, synthesize and provide the best final answer to the original task. ",
          "CRITICAL: Return ONLY the final answer itself, as if you were directly answering the original task. ",
          "DO NOT write instructions, DO NOT mention the agents or their discussion, ",
          "DO NOT use phrases like 'Write...', 'The final answer is...', or 'Based on...'. ",
          "Just provide the direct answer to the task."
        )

        private$.lead_budget_check()
        on.exit(private$.update_cost(), add = TRUE)
        final_response <- private$.safe_chat(synthesis_prompt)
      }

      result <- list(
        prompt = prompt,
        agent_1_name = agent_1$name,
        agent_2_name = agent_2$name,
        consensus_reached = consensus_reached,
        iterations_used = length(dialog_history),
        dialog_history = dialog_history,
        final_response = final_response
      )

      self$dialog_history[[length(self$dialog_history) + 1]] <- result

      cli::cli_alert_success("Dialog completed.")

      return(result)

    }
  ),

  private = list(

    # Default description when the lead is used as a tool: its instruction
    # is the planning prompt, so its team is described instead.
    .tool_description = function() {
      team <- vapply(self$agents, function(agent) agent$name, character(1))
      paste0(
        "Ask '", self$name, "', who splits a task into steps and hands them to a team of agents",
        if (length(team)) paste0(" (", paste(team, collapse = ", "), ")") else "",
        "."
      )
    },

    .pending = list(),

    # Execute agent-delegation steps from `start_index` through the end of
    # self$agents_interaction. Shared by $invoke() (start_index = 1) and
    # $resume() (start_index = the step after the one just confirmed). In
    # "console" mode, an HITL step blocks on .human_confirm() exactly as
    # before. In "pause" mode, it instead returns a mini007_pending object
    # immediately instead of continuing the loop. `on_event` is the streaming
    # callback of the current $invoke()/$resume() call (NULL when not
    # streaming); sub-agent events are forwarded to it tagged with the step.
    # The lead's budget covers its own calls; checked before each of them.
    .lead_budget_check = function() {
      if (!is.na(self$budget)) private$.check_budget()
    },

    .run_steps = function(start_index, on_event = NULL) {
      if (start_index > length(self$agents_interaction)) {
        final <- self$agents_interaction[[length(self$agents_interaction)]]$response
        emit_event(on_event, new_event("lead_output", self$name, text = final))
        return(final)
      }

      for (i in seq.int(start_index, length(self$agents_interaction))) {
        step <- self$agents_interaction[[i]]

        idx <- which(sapply(self$agents, function(agent) agent$agent_id == step$agent_id))
        selected_agent <- self$agents[[idx]]

        prompt_to_consider <- step$prompt
        if (i > 1) {
          prev_resp <- self$agents_interaction[[i - 1]]$response
          prompt_to_consider <- paste(
            "\n\nBefore answering consider the previous response:\n", prev_resp,
            "\n\n--- Task ---\n", prompt_to_consider
          )
        }

        step <- private$.execute_step(i, step, selected_agent, prompt_to_consider, on_event)
        step$edited_by_hitl <- FALSE
        self$agents_interaction[[i]] <- step

        # After a reassignment, point the plan at the agent that did best, so
        # that re-running the same prompt starts with it.
        agent_fields <- c("agent_id", "agent_name", "model_provider", "model_name")
        if (i <= length(self$plan) && !identical(self$plan[[i]]$agent_id, step$agent_id)) {
          self$plan[[i]][agent_fields] <- step[agent_fields]
        }

        if (!is.null(self$hitl_steps) && i %in% self$hitl_steps) {
          if (identical(self$hitl_mode, "pause")) {
            request_id <- uuid::UUIDgenerate()
            private$.pending[[request_id]] <- list(step = i)
            pending <- new_pending(
              request_id      = request_id,
              step            = i,
              station         = step$agent_name,
              input           = step$prompt,
              proposed_output = step$response
            )
            emit_event(on_event, new_event(
              "hitl_request", self$name,
              pending = pending, task = i, agent = step$agent_name
            ))
            return(pending)
          }
          private$.human_confirm(i)
        }
      }

      final <- self$agents_interaction[[length(self$agents_interaction)]]$response
      emit_event(on_event, new_event("lead_output", self$name, text = final))
      final
    },

    # Run one plan step. Without validation this is a single delegation. With
    # validation (see $set_validation()), every response is judged; a
    # rejected one is handed to the next best agent, up to `max_reassign`
    # times, and the best-scoring attempt is kept. With a memory attached,
    # judged attempts are recorded as outcomes and lessons.
    .execute_step = function(i, step, selected_agent, prompt_to_consider, on_event) {
      attempts <- list()
      tried <- character(0)

      repeat {
        tried <- c(tried, step$agent_id)

        agent_prompt <- prompt_to_consider
        # An agent with its own memory adds its lessons itself in $invoke().
        if (!is.null(self$memory) && is.null(selected_agent$memory)) {
          agent_prompt <- prompt_with_lessons(
            agent_prompt,
            self$memory$search(step$prompt, k = private$.memory_k)
          )
        }

        emit_event(on_event, new_event(
          "task_started", self$name,
          task = i, agent = step$agent_name, prompt = agent_prompt
        ))

        response <- invoke_with_events(
          selected_agent, agent_prompt,
          forward_events(on_event, task = i, agent = step$agent_name)
        )

        emit_event(on_event, new_event(
          "task_completed", self$name, text = response,
          task = i, agent = step$agent_name
        ))

        if (is.null(self$validation)) {
          step$response <- response
          return(step)
        }

        verdict <- private$.judge_step(step$prompt, response)
        private$.remember_verdict(step, verdict)

        emit_event(on_event, new_event(
          "task_validated", self$name,
          task = i, agent = step$agent_name,
          score = verdict$score, valid = verdict$valid, feedback = verdict$feedback
        ))

        attempts[[length(attempts) + 1L]] <- list(
          agent_id       = step$agent_id,
          agent_name     = step$agent_name,
          model_provider = step$model_provider,
          model_name     = step$model_name,
          response       = response,
          score          = verdict$score,
          valid          = verdict$valid,
          feedback       = verdict$feedback
        )

        if (verdict$valid || length(attempts) > self$validation$max_reassign) break

        next_id <- private$.match_agent_to_task(step$prompt, exclude = tried)
        if (is.null(next_id)) break

        selected_agent <- self$agents[[private$.agent_index(next_id)]]

        emit_event(on_event, new_event(
          "task_reassigned", self$name,
          task = i, from = step$agent_name, to = selected_agent$name,
          score = verdict$score
        ))
        cli::cli_alert_warning(
          "Step {i}: {step$agent_name} scored {verdict$score}, reassigning to {selected_agent$name}."
        )

        step$agent_id       <- selected_agent$agent_id
        step$agent_name     <- selected_agent$name
        step$model_provider <- selected_agent$model_provider
        step$model_name     <- selected_agent$model_name
      }

      scores <- vapply(attempts, function(a) a$score, numeric(1))
      best <- attempts[[which.max(scores)]]

      step$agent_id       <- best$agent_id
      step$agent_name     <- best$agent_name
      step$model_provider <- best$model_provider
      step$model_name     <- best$model_name
      step$response       <- best$response
      step$score          <- best$score
      step$valid          <- best$valid
      step$feedback       <- best$feedback
      step$attempts       <- attempts

      step
    },

    # Judge a delegated response against the validation criteria. When a
    # memory is attached, the same call also distills a lesson, so learning
    # costs no extra request.
    .judge_step = function(task, response) {
      private$.lead_budget_check()
      learn <- !is.null(self$memory)

      fields <- list(
        score = ellmer::type_number(
          description = "How well the response satisfies the criteria, from 0 (worst) to 1 (best)."
        ),
        feedback = ellmer::type_string(
          description = "Short explanation of the score."
        )
      )
      if (learn) {
        fields$lesson <- ellmer::type_string(
          description = paste(
            "One reusable lesson, at most two sentences, for an agent facing similar tasks:",
            "the strategy that worked, or what to avoid and do instead.",
            "Do not mention details that only apply to this exact input."
          )
        )
      }

      judge_prompt <- paste0(
        "Validation criteria: ", self$validation$criteria, "\n\n",
        "Task:\n", task, "\n\n",
        "Response to evaluate:\n", response
      )

      original_system_prompt <- self$llm_object$get_system_prompt()
      self$llm_object$set_system_prompt(value = paste0(
        "You are a response validation assistant. Evaluate responses objectively ",
        "against the given criteria."
      ))
      on.exit(
        self$llm_object$set_system_prompt(value = original_system_prompt),
        add = TRUE,
        after = FALSE
      )

      result <- tryCatch(
        self$llm_object$chat_structured(
          judge_prompt,
          type = do.call(ellmer::type_object, fields)
        ),
        error = function(e) {
          cli::cli_abort(
            c(
              "LeadAgent {.val {self$name}} could not validate a delegated response.",
              "x" = conditionMessage(e)
            ),
            parent = e,
            call = NULL
          )
        }
      )

      score <- as.numeric(result$score)
      list(
        score    = score,
        valid    = isTRUE(score >= self$validation$threshold),
        feedback = as.character(result$feedback),
        lesson   = if (learn) as.character(result$lesson) else NULL
      )
    },

    .remember_verdict = function(step, verdict) {
      if (is.null(self$memory)) return(invisible(NULL))

      self$memory$add_outcome(
        agent_name = step$agent_name,
        task = step$prompt,
        success = verdict$valid,
        score = verdict$score,
        source = "validation"
      )

      if (length(verdict$lesson) == 1L && nzchar(trimws(verdict$lesson))) {
        self$memory$add_lesson(
          lesson = verdict$lesson,
          task = step$prompt,
          agent_name = step$agent_name,
          score = verdict$score,
          success = verdict$valid
        )
      }

      invisible(NULL)
    },

    # Record a human decision at an HITL step. An edit is the strongest
    # signal there is, so it is also distilled into a lesson.
    .remember_hitl = function(step, action, edited_response = NULL) {
      if (is.null(self$memory)) return(invisible(NULL))

      self$memory$add_outcome(
        agent_name = step$agent_name,
        task = step$prompt,
        success = identical(action, "continue"),
        source = "hitl"
      )

      if (identical(action, "edit")) {
        lesson <- private$.distill_lesson(
          task = step$prompt,
          response = step$response,
          verdict = paste0(
            "Rejected by a human reviewer, who replaced the response with:\n",
            edited_response
          )
        )
        self$memory$add_lesson(
          lesson = lesson,
          task = step$prompt,
          agent_name = step$agent_name,
          success = FALSE
        )
      }

      invisible(NULL)
    },

    .agent_index = function(agent_id) {
      which(vapply(self$agents, function(agent) agent$agent_id == agent_id, logical(1)))
    },

    # One line per agent summarising its past outcomes, for the matching
    # prompt. Empty when no memory is attached or the agent has no history.
    .track_record_line = function(agent_name) {
      if (is.null(self$memory)) return("")

      record <- self$memory$track_record(agent_name)
      if (record$n_tasks == 0L) return("")

      own <- Filter(function(o) identical(o$agent_name, agent_name), self$memory$outcomes)
      recent <- own[seq.int(max(1L, length(own) - 2L), length(own))]
      recent <- vapply(recent, function(o) {
        task <- o$task
        if (nchar(task) > 80) task <- paste0(substr(task, 1, 77), "...")
        paste0("[", if (isTRUE(o$success)) "passed" else "failed", "] ", task)
      }, character(1))

      paste0(
        "\nTrack record: ", record$n_tasks, " past task(s), ", record$n_success, " passed",
        if (!is.na(record$mean_score)) paste0(", mean score ", round(record$mean_score, 2)) else "",
        "\nRecent tasks:\n", paste0("  ", recent, collapse = "\n")
      )
    },

    .analyze_prompt = function(prompt) {

      result <- private$.safe_chat(lead_planning_request(prompt, self$agents))

      tasks <- unlist(strsplit(result, "\n"))
      tasks <- trimws(tasks)
      tasks <- tasks[tasks != ""]

      return(tasks)
    },

    # Pick the agent best suited to `task` and return its ID. Agents whose ID
    # is in `exclude` are not considered; NULL is returned when none is left.
    # With a memory attached, each agent's track record is shown to the LLM.
    .match_agent_to_task = function(task, exclude = character(0)) {

      candidates <- Filter(function(agent) !agent$agent_id %in% exclude, self$agents)
      if (length(candidates) == 0L) return(NULL)

      agent_descriptions <- vapply(candidates, function(agent) {
        paste0(
          "----------------",
          "\nID: ", agent$agent_id,
          "\nName: ", agent$name,
          "\nInstruction: ", agent$instruction,
          private$.track_record_line(agent$name),
          "\n---------------"
        )
      }, character(1))

      system_prompt <- paste0(
        "You are an agent-matching assistant. ",
        "Given a task and a list of available agents with their instructions, names and IDs, ",
        "pick the best-suited agent (only one) and return ONLY its ID (no explanation). The ID has a UUID structure",
        " The structure of the Agent starts with the ID and finishes with the Instruction.",
        if (!is.null(self$memory)) paste0(
          " Some agents list a track record of past tasks: prefer agents that passed ",
          "similar tasks and avoid agents that failed them."
        ) else ""
      )

      base_system_prompt <- self$llm_object$get_system_prompt()

      self$llm_object$set_system_prompt(value = system_prompt)
      on.exit(
        self$llm_object$set_system_prompt(value = base_system_prompt),
        add = TRUE,
        after = FALSE
      )

      user_message <- paste(
        "Task:", task, "\n\n",
        "Available agents:\n",
        paste(agent_descriptions, collapse = "\n\n")
      )

      agent_id <- private$.safe_chat(
        user_message
      )

      checkmate::assert_string(agent_id)

      # ellmer returns a classed `ellmer_output` string: keep only the text.
      agent_id <- trimws(as.character(agent_id))

      agent_ids <- unlist(lapply(candidates, function(agent) agent$agent_id))

      if (!agent_id %in% agent_ids) {
        cli::cli_abort("LLM returned invalid agent_id: {agent_id}")
      }

      return(agent_id)

    },

    .human_confirm = function(step_index) {

      step <- self$agents_interaction[[step_index]]

      cli::cli_rule(left = "HITL Step {step_index}")
      cli::cli_text("Agent: {.strong {step$agent_name}}")
      cli::cli_alert_info("Prompt:")
      cli::cli_text("{.italic {step$prompt}}")
      cli::cli_alert_info("Response:")
      cli::cli_text("{.italic {step$response}}")

      cli::cli_text(cli::cli_ul(c(
        "[1] Continue with this response ---",
        "[2] Edit the response ---",
        "[3] Stop the workflow ---"
      )))

      repeat {
        answer <- readline("Your choice [1/2/3]: ")
        if (nzchar(answer) && answer %in% c("1", "2", "3")) break
        cli::cli_alert_warning("Invalid input. Please enter 1, 2, or 3.")
      }

      action <- c("1" = "continue", "2" = "edit", "3" = "abort")[[answer]]
      new_response <- if (answer == "2") readline("(->) Enter edited response: ") else NULL
      private$.remember_hitl(step, action, edited_response = new_response)

      if (answer == "2") {
        step$response <- new_response
        step$edited_by_hitl <- TRUE
        cli::cli_alert_success("Response updated.")
      } else if (answer == "3") {
        cli::cli_alert_danger("Workflow manually stopped at step {step_index}.")
        cli::cli_abort("HITL: Execution stopped by user.")
      } else {
        cli::cli_alert_success("Continuing with original response.")
      }

      self$agents_interaction[[step_index]] <- step
    }
  )
)

# The system prompt of the LeadAgent's planner. Splitting is the exception:
# a simple request is one subtask, so that one agent answers it once.
lead_planning_prompt <- paste(
  "You are the planner of a team of agents. You receive a user request and",
  "the list of the team's agents, and you return the subtasks the team must",
  "perform, in order. You never answer or carry out the request yourself.",
  "",
  "Use as few subtasks as possible:",
  "- A simple request (a single question, or a single thing to do) is ONE subtask:",
  "  return the request itself, unchanged. For example, 'What are the dangers for",
  "  polar bears?' is one subtask, not one subtask per danger.",
  "- Start a new subtask only when the work moves to a different agent (for",
  "  example: research, then translation), or when a step needs the result of",
  "  the previous one.",
  "- Never split a question into several questions for the same agent, and",
  "  never repeat a subtask. Work that one agent can do in one go is one subtask.",
  "- Make each subtask self-contained: include what the agent needs to know.",
  "  Do not name the agents in the subtasks.",
  "",
  "Return only the subtasks, as plain text, one per line, without numbering,",
  "bullets or comments.",
  sep = "\n"
)

# The planner's message: the request and the agents it can be split between.
lead_planning_request <- function(prompt, agents) {
  team <- vapply(agents, function(agent) {
    instruction <- agent$instruction
    instruction <- if (is.character(instruction) && length(instruction) == 1L) {
      gsub("\\s+", " ", instruction)
    } else {
      ""
    }
    if (nchar(instruction) > 200L) instruction <- paste0(substr(instruction, 1L, 197L), "...")
    paste0("- ", agent$name, if (nzchar(instruction)) paste0(": ", instruction))
  }, character(1))
  paste0(
    "Request:\n", prompt, "\n\n",
    "The team's agents:\n", paste(team, collapse = "\n")
  )
}
