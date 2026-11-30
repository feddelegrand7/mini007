#' ArchitectAgent: An Agent that Designs and Builds Multi-Agent Workflows
#'
#' @description
#' An `ArchitectAgent` interviews you about what you need, then designs and
#' builds the agents and the [Workflow] that does it. It works in three steps:
#'
#' 1. **Interview** (\code{$interview()}): it asks one question at a time
#'    about the task and the prompts the workflow will receive, the expected
#'    output, what matters most (low cost, reliability, speed or a balance),
#'    which of your models it may use, how many agents you want, a budget,
#'    whether a review step is wanted and whether steps may run in parallel.
#'    It skips what you have already answered and stops once it knows enough.
#' 2. **Blueprint** (\code{$draft_blueprint()}): it designs the agents. Each
#'    one gets a name, a system prompt, its task in the workflow, one of your
#'    models, an effort level (`"low"`, `"medium"` or `"high"`) and the agents
#'    whose results it needs. Agents that do not depend on each other are put
#'    in the same stage and can run in parallel.
#' 3. **Build** (\code{$build()}): it creates the [Agent]s and wires them
#'    into a [Workflow], stage by stage.
#'
#' \code{$design()} runs the three steps in a row and shows you the blueprint
#' before building it, so you can ask for changes first.
#'
#' @details
#' **Models.** The architect can only assign the models you give it in
#' `models`, a named list of ellmer chat objects; the names are the labels it
#' chooses from. It reads each model's provider, name and price (from
#' [set_prices()] or ellmer's price table) to weigh cost against capability,
#' plus any note you give in `model_notes`.
#'
#' **Effort.** An agent's effort level shapes its system prompt: a `"low"`
#' effort agent is told to answer directly and briefly, a `"high"` effort
#' agent to reason step by step and check its work. Effort also guides the
#' choice of model: when cost matters most, the architect favours cheap
#' models and low effort; when reliability matters most, strong models and
#' high effort for the critical steps. To also set a provider-level
#' reasoning effort, pass the same model several times with different
#' `params`, eg. `"gpt-5-mini (low)" = ellmer::chat_openai(model =
#' "gpt-5-mini", params = ellmer::params(reasoning_effort = "low"))`, and
#' describe them in `model_notes`.
#'
#' **The built workflow.** Its first station, `"intake"`, receives your
#' request. Every agent is then sent the request, its own task and the
#' results of the agents it depends on, and nothing else. A stage of several
#' agents runs as a parallel group (between a `"fork_<n>"` and a
#' `"join_<n>"` station) when `parallel = TRUE`, and one agent after another
#' otherwise. The workflow's result is the last stage's output. It is built
#' with `use_cache = FALSE`, since each agent reads the current request
#' rather than only its station input.
#'
#' The interview and design calls go through the architect's own
#' `llm_object`, so they add to its turn history and its cost, like any
#' [Agent]'s.
#'
#' @export
ArchitectAgent <- R6::R6Class(
  classname = "ArchitectAgent",
  inherit = Agent,

  public = list(

    #' @field models Named list of ellmer chat objects the architect may
    #'   assign to the agents it designs.
    models = list(),
    #' @field model_notes Named character vector of notes about the models
    #'   (eg. `"fast but weak at reasoning"`), keyed by model label.
    model_notes = character(),
    #' @field transcript The interview so far: a list of question/answer
    #'   pairs, each with `question`, `options` and `answer`.
    transcript = list(),
    #' @field blueprint The latest design, a `mini007_blueprint`, or `NULL`.
    blueprint = NULL,
    #' @field workflow The latest [Workflow] built by \code{$build()}, or
    #'   `NULL`.
    workflow = NULL,
    #' @field built_agents Named list of the [Agent]s created by the latest
    #'   \code{$build()}.
    built_agents = list(),

    #' @description
    #' Creates a new ArchitectAgent.
    #' @param name A short name for the architect (eg. `"architect"`).
    #' @param llm_object The ellmer chat object the architect itself uses to
    #'   interview and design. It must support structured output.
    #' @param models A named list of ellmer chat objects that the designed
    #'   agents may use. Each name is the label the architect sees and
    #'   assigns. Defaults to `llm_object` alone, labelled with its model
    #'   name.
    #' @param model_notes Optional named character vector of notes about the
    #'   models, keyed by label: strengths, limits, speed, reasoning effort.
    #' @param budget Budget in US$ for the architect's own calls, as in
    #'   [Agent].
    #' @examples \dontrun{
    #' architect <- ArchitectAgent$new(
    #'   name = "architect",
    #'   llm_object = ellmer::chat_openai(model = "gpt-4.1", echo = "none"),
    #'   models = list(
    #'     "gpt-4.1-nano" = ellmer::chat_openai(model = "gpt-4.1-nano", echo = "none"),
    #'     "gpt-4.1-mini" = ellmer::chat_openai(model = "gpt-4.1-mini", echo = "none"),
    #'     "gpt-4.1" = ellmer::chat_openai(model = "gpt-4.1", echo = "none")
    #'   )
    #' )
    #'
    #' # Answers questions in the console, shows the blueprint, then builds it
    #' wf <- architect$design(
    #'   "Write a short, well-sourced travel guide for any Algerian wilaya."
    #' )
    #' wf$visualize()
    #' wf$run("Tamanrasset, with a focus on the Hoggar mountains")
    #' }
    initialize = function(name, llm_object, models = NULL, model_notes = NULL,
                          budget = NA) {
      super$initialize(
        name = name,
        instruction = architect_system_prompt,
        llm_object = llm_object,
        budget = budget
      )

      if (is.null(models)) {
        models <- stats::setNames(list(llm_object), self$model_name)
      }
      self$models <- check_model_catalog(models)

      if (!is.null(model_notes)) {
        checkmate::assert_character(model_notes, any.missing = FALSE, names = "unique")
        unknown <- setdiff(names(model_notes), names(self$models))
        if (length(unknown)) {
          cli::cli_abort("{.arg model_notes} names models that are not in {.arg models}: {.val {unknown}}.")
        }
        self$model_notes <- model_notes
      }
    },

    #' @description
    #' Runs the whole design: interviews you, drafts a blueprint, shows it
    #' and, once you approve it, builds the workflow.
    #'
    #' After showing the blueprint, it asks whether to build it. Answer
    #' `"yes"` to build, `"cancel"` to stop without building, or describe the
    #' changes you want and it revises the blueprint and asks again.
    #' @param goal Optional description of what the workflow should do. When
    #'   `NULL`, the interview starts by asking for it.
    #' @param max_questions `[integer(1)]` The largest number of interview
    #'   questions. Defaults to 8.
    #' @param ask `[function | NULL]` How questions are put to you: a
    #'   \code{function(question, options)} returning the answer as a string.
    #'   `options` is a character vector of suggested answers, possibly empty.
    #'   Defaults to a console prompt, which needs an interactive session.
    #' @param confirm `[logical(1)]` Whether to show the blueprint and ask
    #'   before building. Defaults to `TRUE`.
    #' @param parallel `[logical(1)]` Passed to \code{$build()}.
    #' @return The built [Workflow], or `NULL` (invisibly) when cancelled.
    design = function(goal = NULL, max_questions = 8, ask = NULL,
                      confirm = TRUE, parallel = TRUE) {
      checkmate::assert_flag(confirm)
      ask <- ask %||% console_ask

      self$interview(goal = goal, max_questions = max_questions, ask = ask)
      self$draft_blueprint()

      while (confirm) {
        print(self$blueprint)
        answer <- trimws(as.character(ask(
          "Build this workflow? Answer yes, cancel, or describe what to change.",
          c("yes", "cancel")
        )))
        if (tolower(answer) %in% c("yes", "y", "build", "ok")) break
        if (tolower(answer) %in% c("cancel", "no", "n", "stop", "")) {
          cli::cli_alert_info("Design cancelled; the blueprint is kept in {.field $blueprint}.")
          return(invisible(NULL))
        }
        self$revise(answer)
      }

      self$build(parallel = parallel)
    },

    #' @description
    #' Interviews you about the workflow you need, one question at a time,
    #' until the architect knows enough or `max_questions` is reached. Answer
    #' `"done"` to stop early; an empty answer leaves that choice to the
    #' architect. Calling it again continues the same interview.
    #' @param goal Optional description of what the workflow should do.
    #' @param max_questions `[integer(1)]` The largest number of questions.
    #' @param ask `[function | NULL]` See \code{$design()}.
    #' @return The transcript (a list of question/answer pairs), invisibly.
    interview = function(goal = NULL, max_questions = 8, ask = NULL) {
      if (!is.null(goal)) checkmate::assert_string(goal, min.chars = 1)
      checkmate::assert_count(max_questions)
      ask <- ask %||% console_ask
      checkmate::assert_function(ask)

      if (!is.na(self$budget)) private$.check_budget()

      if (!is.null(goal)) {
        private$.record("What should the workflow do?", character(), goal)
      }

      prompt <- paste0(
        "Interview the user to design their workflow. ",
        "You may ask at most ", max_questions, " questions.\n\n",
        "Models the agents may use:\n", private$.model_catalog(), "\n\n",
        transcript_text(self$transcript)
      )

      asked <- 0L
      while (asked < max_questions) {
        step <- private$.structured(prompt, interview_type(), "interview the user")
        question <- trimws(paste(as.character(step$question), collapse = " "))
        if (isTRUE(as.logical(step$done)) || !nzchar(question)) break

        options <- as.character(unlist(step$options))
        options <- options[!is.na(options) & nzchar(trimws(options))]

        answer <- trimws(paste(as.character(ask(question, options)), collapse = " "))
        asked <- asked + 1L

        if (tolower(answer) %in% c("done", "stop", "enough")) {
          private$.record(question, options, "(The user ended the interview here.)")
          break
        }
        if (!nzchar(answer)) answer <- "(No answer: decide yourself.)"
        private$.record(question, options, answer)

        prompt <- paste0(
          "Answer: ", answer, "\n\n",
          "Questions left: ", max_questions - asked, "."
        )
      }

      private$.sync_cost()
      invisible(self$transcript)
    },

    #' @description
    #' Designs the agents and their stages from the interview.
    #' @return The blueprint, a `mini007_blueprint`: a list with `name`,
    #'   `summary`, `priority`, `rationale`, `agents` (one list per agent,
    #'   with `name`, `instruction`, `task`, `model`, `effort`, `budget`,
    #'   `depends_on` and `reason`) and `stages` (a list of character vectors
    #'   of agent names; the agents of one stage can run in parallel).
    draft_blueprint = function() {
      if (!length(self$transcript)) {
        cli::cli_abort(c(
          "ArchitectAgent {.val {self$name}} has nothing to design from yet.",
          "i" = "Run {.code $interview()} first, or {.code $design()}."
        ))
      }
      if (!is.na(self$budget)) private$.check_budget()

      prompt <- paste0(
        "Design the workflow now.\n\n",
        "Models the agents may use:\n", private$.model_catalog(), "\n\n",
        transcript_text(self$transcript), "\n\n",
        blueprint_rules
      )
      private$.set_blueprint(private$.structured(prompt, private$.blueprint_type(), "design the workflow"))
    },

    #' @description
    #' Revises the blueprint following your feedback (eg. `"use only two
    #' agents"` or `"put the reviewer on the strongest model"`).
    #' @param feedback What to change, in plain words.
    #' @return The revised blueprint.
    revise = function(feedback) {
      checkmate::assert_string(feedback, min.chars = 1)
      if (is.null(self$blueprint)) {
        cli::cli_abort("There is no blueprint to revise yet; run {.code $draft_blueprint()} first.")
      }
      if (!is.na(self$budget)) private$.check_budget()

      private$.record("What should change in the blueprint?", character(), feedback)
      prompt <- paste0(
        "Revise this blueprint following the user's feedback. Keep what the ",
        "feedback does not ask to change.\n\n",
        "Current blueprint:\n", blueprint_text(self$blueprint), "\n\n",
        "Feedback: ", feedback, "\n\n",
        "Models the agents may use:\n", private$.model_catalog(), "\n\n",
        blueprint_rules
      )
      private$.set_blueprint(private$.structured(prompt, private$.blueprint_type(), "revise the blueprint"))
    },

    #' @description
    #' Creates the blueprint's agents and wires them into a [Workflow].
    #' @param blueprint The blueprint to build. Defaults to `$blueprint`.
    #' @param parallel `[logical(1)]` Whether a stage of several agents runs
    #'   as a parallel group. If so, the workflow's daemons are started (one
    #'   per agent of the widest stage); shut them down with
    #'   \code{wf$set_daemons(0)}. With `FALSE`, its agents run one after
    #'   another. Defaults to `TRUE`.
    #' @return The [Workflow]. The agents are in `$built_agents`.
    build = function(blueprint = self$blueprint, parallel = TRUE) {
      checkmate::assert_flag(parallel)
      if (is.null(blueprint)) {
        cli::cli_abort("There is no blueprint to build; run {.code $design()} or {.code $draft_blueprint()} first.")
      }
      if (!inherits(blueprint, "mini007_blueprint")) {
        cli::cli_abort("{.arg blueprint} must be a {.cls mini007_blueprint}.")
      }

      ctx <- new.env(parent = emptyenv())
      ctx$request <- ""
      ctx$outputs <- list()

      agents <- list()
      for (spec in blueprint$agents) {
        llm <- self$models[[spec$model]]
        if (is.null(llm)) {
          cli::cli_abort("Agent {.val {spec$name}} uses the unknown model {.val {spec$model}}.")
        }
        agents[[spec$name]] <- Agent$new(
          name = spec$name,
          instruction = with_effort(spec$instruction, spec$effort),
          llm_object = llm,
          budget = spec$budget
        )
      }

      wf <- Workflow$new(blueprint$name, description = blueprint$summary, use_cache = FALSE)
      quietly(wf$add_station(
        "intake",
        function(input) {
          ctx$request <- input
          ctx$outputs <- list()
          input
        },
        description = "Receives the request"
      ))
      quietly(wf$set_entry("intake"))

      widest <- max(lengths(blueprint$stages))
      if (parallel && widest > 1L) quietly(wf$set_daemons(widest))

      prev <- "intake"
      for (k in seq_along(blueprint$stages)) {
        stage <- blueprint$stages[[k]]
        for (agent_name in stage) {
          spec <- blueprint$agents[[agent_name]]
          quietly(wf$add_station(
            agent_name,
            stage_handler(agents[[agent_name]], spec, ctx),
            description = spec$task
          ))
        }

        if (parallel && length(stage) > 1L) {
          fork <- paste0("fork_", k)
          join <- paste0("join_", k)
          quietly({
            wf$add_station(fork, identity, description = "Starts the parallel stage")
            wf$add_station(join, identity, description = "Gathers the parallel results")
            wf$add_route(prev, fork)
            wf$add_parallel_group(fork, stage, to = join, merge_fn = stage_merger(ctx))
          })
          prev <- join
        } else {
          for (agent_name in stage) {
            quietly(wf$add_route(prev, agent_name))
            prev <- agent_name
          }
        }
      }

      self$workflow <- wf
      self$built_agents <- agents
      cli::cli_alert_success(
        "Built workflow {.val {blueprint$name}}: {length(agents)} agent{?s} in {length(blueprint$stages)} stage{?s}."
      )
      wf
    }
  ),

  private = list(

    .record = function(question, options, answer) {
      self$transcript[[length(self$transcript) + 1L]] <- list(
        question = question,
        options = options,
        answer = answer
      )
    },

    .sync_cost = function() {
      cost <- llm_cost(self$llm_object)
      if (!is.na(cost)) self$cost <- as.numeric(round(cost, 4))
      private$.set_messages_from_turns()
    },

    .structured = function(prompt, type, what) {
      result <- tryCatch(
        self$llm_object$chat_structured(prompt, type = type),
        error = function(e) {
          cli::cli_abort(
            c(
              "ArchitectAgent {.val {self$name}} could not {what}.",
              "x" = conditionMessage(e)
            ),
            parent = e,
            call = NULL
          )
        }
      )
      private$.sync_cost()
      result
    },

    .set_blueprint = function(raw) {
      self$blueprint <- normalize_blueprint(raw, names(self$models))
      self$blueprint
    },

    .model_catalog = function() {
      labels <- names(self$models)
      lines <- vapply(labels, function(label) {
        llm <- self$models[[label]]
        provider <- llm$get_provider()
        price <- model_price(provider@name, provider@model)
        price_text <- if (is.null(price)) {
          "price unknown"
        } else {
          sprintf("$%s in / $%s out per 1M tokens", format(price$input), format(price$output))
        }
        note <- if (label %in% names(self$model_notes)) paste0(" Note: ", self$model_notes[[label]]) else ""
        sprintf("- %s: %s %s, %s.%s", label, provider@name, provider@model, price_text, note)
      }, character(1))
      paste(lines, collapse = "\n")
    },

    .blueprint_type = function() {
      ellmer::type_object(
        name = ellmer::type_string(
          description = "A short snake_case name for the workflow."
        ),
        summary = ellmer::type_string(
          description = "One or two sentences on what the workflow does."
        ),
        priority = ellmer::type_enum(
          values = c("cost", "reliability", "speed", "balanced"),
          description = "What the user said matters most."
        ),
        rationale = ellmer::type_string(
          description = "Two or three sentences on the design: why these agents, models and effort levels, and what runs in parallel."
        ),
        agents = ellmer::type_array(
          items = ellmer::type_object(
            name = ellmer::type_string(
              description = "Unique snake_case name, eg. 'researcher'."
            ),
            instruction = ellmer::type_string(
              description = "The agent's full system prompt: its role, how it works and what its output looks like."
            ),
            task = ellmer::type_string(
              description = "What this agent does in this workflow, in one or two sentences."
            ),
            model = ellmer::type_enum(
              values = names(self$models),
              description = "The label of the model this agent uses."
            ),
            effort = ellmer::type_enum(
              values = c("low", "medium", "high"),
              description = "How much care and reasoning this agent should put in."
            ),
            budget = ellmer::type_number(
              description = "Budget cap in US dollars for this agent, or 0 for none. Only set one if the user gave a budget."
            ),
            depends_on = ellmer::type_array(
              items = ellmer::type_string(),
              description = "Names of the agents whose results this agent needs. Empty if it only needs the request."
            ),
            reason = ellmer::type_string(
              description = "One sentence on why this model and effort level."
            )
          ),
          description = "The agents, in the order they would run."
        )
      )
    }
  )
)

#' @export
print.mini007_blueprint <- function(x, ...) {
  cli::cli_h2("Blueprint: {x$name}")
  cli::cli_text(x$summary)
  cli::cli_text("{.strong Priority:} {x$priority}")
  if (nzchar(x$rationale)) cli::cli_text("{.strong Design:} {x$rationale}")

  for (k in seq_along(x$stages)) {
    stage <- x$stages[[k]]
    label <- if (length(stage) > 1L) " (parallel)" else ""
    cli::cli_h3("Stage {k}{label}")
    for (agent_name in stage) {
      spec <- x$agents[[agent_name]]
      deps <- if (length(spec$depends_on)) paste0(", uses ", paste(spec$depends_on, collapse = ", ")) else ""
      budget <- if (!is.na(spec$budget)) sprintf(", budget $%s", format(spec$budget)) else ""
      cli::cli_text("{.strong {spec$name}} [{spec$model}, {spec$effort} effort{budget}{deps}]")
      cli::cli_text("  {spec$task}")
      if (nzchar(spec$reason)) cli::cli_text("  {.emph {spec$reason}}")
    }
  }
  invisible(x)
}

# -- helpers -------------------------------------------------------------------

`%||%` <- function(x, y) if (is.null(x)) y else x

architect_system_prompt <- paste(
  "You are a workflow architect. You design teams of LLM agents for a user:",
  "how many agents, what each one does, its system prompt, which model it",
  "uses, how much effort it puts in, and which agents can run in parallel.",
  "",
  "First you interview the user, one question at a time. Cover what you do",
  "not know yet among: the task and the kind of prompts the workflow will",
  "receive (ask for an example), the output they expect (format, length,",
  "language), what matters most (low cost, reliability, speed, or a balance),",
  "which of the available models may be used, how many agents they want or",
  "whether you should decide, a budget, whether a review or validation step",
  "is wanted, and whether steps may run in parallel. Never ask about something",
  "already answered. Keep each question short and offer a few concrete",
  "options when they help. Stop as soon as you know enough to design a good",
  "workflow; when the user leaves a choice to you, decide it yourself.",
  sep = "\n"
)

blueprint_rules <- paste(
  "Design rules:",
  "- Give each agent one clear responsibility and a complete system prompt.",
  "- Respect the number of agents the user asked for; otherwise use as few as the task needs.",
  "- An agent depends only on the agents whose results it really needs. Agents that do not need each other's results must not depend on each other, so they can run in parallel.",
  "- Exactly one agent, the last, delivers the final answer, and every other agent must lead to it. Its output is handed to the user as is, so it must be the deliverable itself (eg. the finished guide), never a review, critique or plan. A reviewer is never last: it comes before a final agent that applies its feedback.",
  "- Assign only the listed models. When cost matters most, prefer the cheapest models and low effort. When reliability matters most, use the strongest models and high effort for the critical steps (planning, synthesis, review). When speed matters most, keep few sequential stages and run work in parallel. For a balance, use cheap models with low effort for simple steps and strong ones for reasoning and synthesis.",
  "- Every agent receives the user's request, its task and the results of the agents it depends on.",
  sep = "\n"
)

interview_type <- function() {
  ellmer::type_object(
    done = ellmer::type_boolean(
      description = "true when you know enough to design the workflow and have no more questions."
    ),
    question = ellmer::type_string(
      description = "The next question for the user, or an empty string when done."
    ),
    options = ellmer::type_array(
      items = ellmer::type_string(),
      description = "Two to five short suggested answers, or an empty array for an open question."
    )
  )
}

check_model_catalog <- function(models) {
  if (inherits(models, "Chat")) {
    cli::cli_abort("{.arg models} must be a named list of ellmer chat objects, not a single one.")
  }
  checkmate::assert_list(models, min.len = 1, names = "unique")
  for (label in names(models)) {
    if (!inherits(models[[label]], "Chat")) {
      cli::cli_abort("Model {.val {label}} in {.arg models} is not an ellmer chat object.")
    }
  }
  models
}

# Price per million tokens: a price registered with set_prices() first, then
# ellmer's own table. NULL when neither knows the model.
model_price <- function(provider, model) {
  price <- tryCatch(lookup_price(provider, model), error = function(e) NULL)
  if (!is.null(price)) return(price)

  table <- tryCatch(get("prices", envir = asNamespace("ellmer")), error = function(e) NULL)
  if (!is.data.frame(table) || !all(c("provider", "model", "input", "output") %in% names(table))) {
    return(NULL)
  }
  rows <- table[tolower(table$provider) == tolower(provider) & table$model == model, , drop = FALSE]
  if ("variant" %in% names(rows) && nrow(rows) > 1L) {
    plain <- rows[is.na(rows$variant) | rows$variant == "", , drop = FALSE]
    if (nrow(plain)) rows <- plain
  }
  if (!nrow(rows)) return(NULL)
  list(input = rows$input[[1L]], output = rows$output[[1L]])
}

transcript_text <- function(transcript) {
  if (!length(transcript)) return("Nothing is known about the workflow yet.")
  qa <- vapply(transcript, function(entry) {
    paste0("Q: ", entry$question, "\nA: ", entry$answer)
  }, character(1))
  paste0("What the user said so far:\n", paste(qa, collapse = "\n\n"))
}

blueprint_text <- function(blueprint) {
  agents <- vapply(blueprint$agents, function(spec) {
    paste0(
      "- ", spec$name, " (model: ", spec$model, ", effort: ", spec$effort,
      ", budget: ", if (is.na(spec$budget)) 0 else spec$budget,
      ", depends on: ", if (length(spec$depends_on)) paste(spec$depends_on, collapse = ", ") else "nothing",
      ")\n  Task: ", spec$task,
      "\n  System prompt: ", spec$instruction
    )
  }, character(1))
  paste0(
    "Name: ", blueprint$name, "\nSummary: ", blueprint$summary,
    "\nPriority: ", blueprint$priority, "\nAgents:\n", paste(agents, collapse = "\n")
  )
}

# ellmer turns an array of objects into a data frame; accept that or a list.
spec_rows <- function(agents) {
  if (is.data.frame(agents)) {
    lapply(seq_len(nrow(agents)), function(i) {
      lapply(as.list(agents[i, , drop = FALSE]), function(col) {
        if (is.list(col)) col[[1L]] else col
      })
    })
  } else {
    agents
  }
}

text_field <- function(x, default = "") {
  x <- as.character(unlist(x))
  x <- x[!is.na(x)]
  if (!length(x)) return(default)
  trimws(paste(x, collapse = " "))
}

snake_name <- function(x, fallback) {
  x <- tolower(gsub("[^A-Za-z0-9]+", "_", text_field(x)))
  x <- gsub("^_+|_+$", "", x)
  if (!nzchar(x)) fallback else x
}

# Turns the LLM's design into a checked blueprint: unique station-safe names,
# known models and dependencies, no cycles, and stages computed from the
# dependencies.
normalize_blueprint <- function(raw, model_labels) {
  rows <- spec_rows(raw$agents)
  if (!length(rows)) {
    cli::cli_abort("The blueprint has no agents.", class = "mini007_invalid_blueprint")
  }

  reserved <- "^(intake|fork_[0-9]+|join_[0-9]+)$"
  raw_names <- vapply(seq_along(rows), function(i) {
    snake_name(rows[[i]]$name, paste0("agent_", i))
  }, character(1))
  agent_names <- ifelse(grepl(reserved, raw_names), paste0(raw_names, "_agent"), raw_names)
  agent_names <- make.unique(agent_names, sep = "_")
  renamed <- stats::setNames(agent_names, raw_names)

  agents <- list()
  for (i in seq_along(rows)) {
    row <- rows[[i]]
    model <- text_field(row$model)
    if (!model %in% model_labels) {
      cli::cli_abort(
        "Agent {.val {agent_names[[i]]}} was given the unknown model {.val {model}}.",
        class = "mini007_invalid_blueprint"
      )
    }
    effort <- tolower(text_field(row$effort, "medium"))
    if (!effort %in% c("low", "medium", "high")) effort <- "medium"

    budget <- suppressWarnings(as.numeric(unlist(row$budget)))
    budget <- if (length(budget) && !is.na(budget[[1L]]) && budget[[1L]] > 0) budget[[1L]] else NA_real_

    deps <- vapply(as.character(unlist(row$depends_on)), snake_name, character(1), fallback = "")
    deps <- unname(ifelse(deps %in% names(renamed), renamed[deps], deps))
    deps <- unique(deps[nzchar(deps) & deps != agent_names[[i]]])
    unknown <- setdiff(deps, agent_names)
    if (length(unknown)) {
      cli::cli_warn("Agent {.val {agent_names[[i]]}} depends on unknown agent{?s} {.val {unknown}}; dropped.")
      deps <- setdiff(deps, unknown)
    }

    agents[[agent_names[[i]]]] <- list(
      name = agent_names[[i]],
      instruction = text_field(row$instruction, "You are a helpful assistant."),
      task = text_field(row$task),
      model = model,
      effort = effort,
      budget = budget,
      depends_on = deps,
      reason = text_field(row$reason)
    )
  }

  priority <- text_field(raw$priority, "balanced")
  structure(
    list(
      name = snake_name(raw$name, "designed_workflow"),
      summary = text_field(raw$summary),
      priority = priority,
      rationale = text_field(raw$rationale),
      agents = agents,
      stages = blueprint_stages(agents)
    ),
    class = "mini007_blueprint"
  )
}

# Groups agents into stages: each stage holds the agents whose dependencies
# are all in earlier stages, so the agents of one stage can run in parallel.
blueprint_stages <- function(agents) {
  remaining <- names(agents)
  done <- character()
  stages <- list()
  while (length(remaining)) {
    ready <- remaining[vapply(remaining, function(name) {
      all(agents[[name]]$depends_on %in% done)
    }, logical(1))]
    if (!length(ready)) {
      cli::cli_abort(
        c(
          "The blueprint's dependencies form a cycle between {.val {remaining}}.",
          "i" = "Ask for a revision with {.code $revise()}."
        ),
        class = "mini007_invalid_blueprint"
      )
    }
    stages[[length(stages) + 1L]] <- ready
    done <- c(done, ready)
    remaining <- setdiff(remaining, ready)
  }
  stages
}

with_effort <- function(instruction, effort) {
  guidance <- switch(
    effort,
    low = "Keep the work light: answer directly and briefly, without long deliberation.",
    medium = "Work carefully and keep your answer focused.",
    high = "Take great care: reason through the problem step by step, check your work for errors and gaps, and be thorough."
  )
  paste0(instruction, "\n\n", guidance)
}

stage_prompt <- function(request, task, inputs) {
  parts <- c(
    paste0("## Request\n", request),
    paste0("## Your task in this workflow\n", task)
  )
  if (length(inputs)) {
    results <- paste0("### ", names(inputs), "\n", unlist(inputs), collapse = "\n\n")
    parts <- c(parts, paste0("## Results from earlier steps\n", results))
  }
  paste(parts, collapse = "\n\n")
}

# The station handler of one designed agent. It reads the request and the
# results it depends on from `ctx`. A handler run in a parallel daemon works
# on a copy of `ctx`, so the stage's merge function records those results.
stage_handler <- function(agent, spec, ctx) {
  force(agent)
  force(spec)
  # Carried in the closure, so a daemon running an older installed mini007
  # still has it.
  make_prompt <- stage_prompt
  function(input) {
    inputs <- ctx$outputs[intersect(spec$depends_on, names(ctx$outputs))]
    out <- agent$invoke(make_prompt(ctx$request, spec$task, inputs))
    out <- paste(as.character(out), collapse = "\n")
    ctx$outputs[[spec$name]] <- out
    out
  }
}

stage_merger <- function(ctx) {
  function(results) {
    for (name in names(results)) {
      ctx$outputs[[name]] <- paste(as.character(results[[name]]), collapse = "\n")
    }
    paste0("## ", names(results), "\n\n", unlist(results), collapse = "\n\n")
  }
}

quietly <- function(expr) {
  suppressMessages(expr)
}

console_ask <- function(question, options) {
  if (!interactive()) {
    cli::cli_abort(c(
      "The architect's questions need an interactive R session.",
      "i" = "Pass {.arg ask}, a {.code function(question, options)} that returns the answer."
    ))
  }
  cli::cli_h3(question)
  if (length(options)) {
    cli::cli_ol(options)
    cli::cli_text("{.emph Type a number, or write your own answer. Type done to stop the questions.}")
  }
  answer <- readline("> ")
  choice <- suppressWarnings(as.integer(answer))
  if (length(options) && !is.na(choice) && choice >= 1L && choice <= length(options)) {
    return(options[[choice]])
  }
  answer
}
