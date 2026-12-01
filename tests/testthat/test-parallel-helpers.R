library(testthat)
library(mini007)

# These helpers normally run inside mirai daemons, where they are hard to
# observe; here they are run in the main process.

queue_agent <- function(name, replies = list()) {
  suppressMessages(Agent$new(name, paste("You are", name), QueueChat$new(replies)))
}

# ── find_agents() ────────────────────────────────────────────────────────────

test_that("find_agents() finds an agent handler once, keyed by its id", {
  agent <- queue_agent("historian")
  found <- mini007:::find_agents(agent)
  expect_named(found, agent$agent_id)
  expect_identical(found[[1]], agent)
})

test_that("find_agents() finds the agents a closure refers to", {
  historian <- queue_agent("historian")
  translator <- queue_agent("translator")
  make_handler <- function(a, b) function(x) b$invoke(a$invoke(x))
  found <- mini007:::find_agents(make_handler(historian, translator))
  expect_setequal(names(found), c(historian$agent_id, translator$agent_id))
})

test_that("find_agents() ignores functions defined at the top level", {
  expect_length(mini007:::find_agents(toupper), 0)
  top_level <- eval(quote(function(x) x), globalenv())
  expect_length(mini007:::find_agents(top_level), 0)
  expect_length(mini007:::find_agents("not a handler"), 0)
})

test_that("find_agents() finds agents called as tools, inside workflows and led by a LeadAgent", {
  historian <- queue_agent("historian")
  guide <- queue_agent("guide")
  suppressMessages(guide$register_tools(list(historian$as_tool())))

  inner <- Workflow$new("inner")
  suppressMessages(inner$add_station("ask", guide))
  wrapped <- suppressMessages(inner$as_agent())

  lead <- suppressMessages(LeadAgent$new("lead", QueueChat$new()))
  translator <- queue_agent("translator")
  suppressMessages(lead$register_agents(list(translator, historian)))

  found_wf <- mini007:::find_agents(wrapped)
  expect_setequal(names(found_wf), c(guide$agent_id, historian$agent_id))

  found_lead <- mini007:::find_agents(lead)
  expect_setequal(names(found_lead), c(lead$agent_id, translator$agent_id, historian$agent_id))
})

# ── capture_agent_states() and apply_agent_states() ──────────────────────────

test_that("the state of an agent can be captured and copied back to the original", {
  original <- queue_agent("historian", list("The Casbah is in Algiers."))
  copy <- original$clone(deep = TRUE)
  fields <- mini007:::agent_state_fields

  before <- mini007:::capture_agent_states(copy, mini007:::find_agents, fields)
  expect_named(before, original$agent_id)
  expect_length(before[[1]]$turns, 0)

  copy$invoke("Where is the Casbah?")

  # Only the agents whose conversation changed are kept.
  changed <- mini007:::capture_agent_states(copy, mini007:::find_agents, fields, before = before)
  expect_named(changed, original$agent_id)
  unchanged <- mini007:::capture_agent_states(copy, mini007:::find_agents, fields, before = changed)
  expect_length(unchanged, 0)

  expect_length(original$llm_object$get_turns(), 0)
  applied <- mini007:::apply_agent_states(changed, original)
  expect_equal(applied, original$agent_id)
  expect_length(original$llm_object$get_turns(), 2)
  expect_equal(tail(original$messages, 1)[[1]]$content, "The Casbah is in Algiers.")
})

test_that("apply_agent_states() skips states of agents it cannot find", {
  agent <- queue_agent("historian")
  expect_equal(mini007:::apply_agent_states(list(), agent), character())
  states <- list(unknown = list(turns = list(), cost_offset = 0, fields = list()))
  expect_equal(mini007:::apply_agent_states(states, agent), "unknown")
  expect_length(agent$llm_object$get_turns(), 0)
})

test_that("collect_parallel() passes values that are not mirai tasks through", {
  values <- mini007:::collect_parallel(list(a = "Oran", b = "Annaba"), list(NULL, NULL))
  expect_equal(values, list(a = "Oran", b = "Annaba"))
})
