# Mock chat shared by the test files.

setClass("Provider", slots = c(name = "character", model = "character"))

# A chat that keeps its turns like ellmer does and answers from a queue of
# replies (then echoes the prompt). $chat_structured() returns `structured`.
QueueChat <- R6::R6Class(
  "Chat",
  public = list(
    system_prompt = "", turns = list(), tools = list(), provider = NULL,
    replies = list(), structured = NULL, prompts = character(),
    initialize = function(replies = list(), structured = NULL) {
      self$replies <- as.list(replies)
      self$structured <- structured
      self$provider <- new("Provider", name = "dummy", model = "v0")
    },
    chat = function(prompt) {
      self$prompts <- c(self$prompts, prompt)
      answer <- if (length(self$replies)) {
        reply <- self$replies[[1L]]
        self$replies <- self$replies[-1L]
        reply
      } else {
        paste("Echo:", prompt)
      }
      self$turns <- c(self$turns, list(
        ellmer::Turn("user", list(ellmer::ContentText(prompt))),
        ellmer::Turn("assistant", list(ellmer::ContentText(answer)))
      ))
      answer
    },
    chat_structured = function(prompt, type) self$structured,
    get_cost = function(include = "all") NA_real_,
    set_system_prompt = function(value) { self$system_prompt <- value },
    get_system_prompt = function() self$system_prompt,
    set_turns = function(turns) {
      self$turns <- Filter(function(turn) !identical(turn@role, "system"), turns)
    },
    get_turns = function(include_system_prompt = FALSE) {
      if (!include_system_prompt) return(self$turns)
      c(list(ellmer::Turn("system", list(ellmer::ContentText(self$system_prompt)))), self$turns)
    },
    register_tools = function(tools) { self$tools <- tools },
    get_tools = function() self$tools,
    set_tools = function(tools) { self$tools <- tools },
    get_provider = function() self$provider
  )
)

