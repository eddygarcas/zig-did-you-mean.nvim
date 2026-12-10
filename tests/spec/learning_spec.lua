local h = require("tests.helpers")
local learning = require("zig-did-you-mean.learning")
local concepts = require("zig-did-you-mean.concepts")
local S = require("zig-did-you-mean.zig").Stage
local H = learning.Help

return {
  help_fades_as_mistakes_are_fixed_alone = function()
    h.eq(H.FULL, learning.help_after(0))
    h.eq(H.NO_FIX, learning.help_after(1))
    h.eq(H.MARK_ONLY, learning.help_after(2))
    h.eq(H.MARK_ONLY, learning.help_after(7))
  end,

  a_mistake_gone_at_the_same_or_a_later_stage_was_fixed = function()
    learning.forget()
    local p = learning.new_progress(nil)
    learning.record_fixed({ ["nil"] = 2, try = 1 }, S.TYPES, { ["nil"] = 1 }, S.TYPES, p)
    h.eq(1, p:fixed("nil"))
    h.eq(1, p:fixed("try"))
    learning.record_fixed({ ["nil"] = 1 }, S.PARSE, {}, S.CLEAN, p)
    h.eq(2, p:fixed("nil"))
  end,

  a_mistake_hidden_by_an_earlier_stage_is_not_fixed = function()
    local p = learning.new_progress(nil)
    learning.record_fixed({ ["string-eq"] = 1 }, S.TYPES, { semicolon = 1 }, S.PARSE, p)
    h.eq(0, p:fixed("string-eq"))
  end,

  the_fix_from_the_plugin_does_not_count = function()
    learning.forget()
    local p = learning.new_progress(nil)
    learning.applied_fix("unless")
    learning.record_fixed({ unless = 2 }, S.PARSE, {}, S.CLEAN, p)
    h.eq(1, p:fixed("unless"), "one of the two was the learner's")
    learning.record_fixed({ unless = 1 }, S.PARSE, {}, S.CLEAN, p)
    h.eq(2, p:fixed("unless"), "the plugin's fix was counted once only")
  end,

  being_stuck_brings_one_level_of_help_back = function()
    local p = learning.new_progress(nil)
    p:solved_alone("nil", 5)
    p:stuck("nil")
    h.eq(H.NO_FIX, p:help("nil"))
    p:stuck("nil")
    h.eq(H.FULL, p:help("nil"))
    p:stuck("nil")
    h.eq(H.FULL, p:help("nil"))
  end,

  progress_is_kept_on_disk = function()
    local path = vim.fn.tempname() .. "/learning.json"
    local p = learning.new_progress(path)
    p:solved_alone("nil", 2)
    h.eq(2, learning.new_progress(path):fixed("nil"))
    h.eq(1, learning.new_progress(path):learned())
  end,

  steps_go_hint_idea_example_and_fade = function()
    learning.forget()
    local p = learning.new_progress(nil)
    local f = { concept = concepts.by_id("nil"), line_text = "    return nil;", docs = "https://ziglang.org/documentation/0.17.1/" }
    h.eq("Give me a hint", learning.step_title(f, p))
    h.has(learning.take_step(f, p).markdown, "**Hint**")
    h.eq("Explain the idea behind this", learning.step_title(f, p))
    local idea = learning.take_step(f, p).markdown
    h.has(idea, "**" .. f.concept.title .. "**")
    h.has(idea, "(https://ziglang.org/documentation/0.17.1/#Optionals)")
    h.has(idea, "an example")
    h.eq("Show an example", learning.step_title(f, p))
    h.has(learning.take_step(f, p).markdown, "```zig\n")
    -- With a fix and full help, the last step is the fix.
    learning.forget()
    f.fix = { line = 5, original = "    return nil;", replacement = "    return null;" }
    learning.take_step(f, p)
    h.has(learning.take_step(f, p).markdown, "the fix")
    h.eq("Did you mean: return null;", learning.step_title(f, p))
    h.eq(f.fix, learning.take_step(f, p).fix)
    -- Fixed alone once: an example instead of the fix.
    learning.forget()
    p:solved_alone("nil")
    learning.take_step(f, p)
    learning.take_step(f, p)
    h.eq("Show an example", learning.step_title(f, p))
    -- Twice: only the mark, and "I'm stuck" brings the hints back.
    p:solved_alone("nil")
    h.has(learning.note("nil", p), "you know this one")
    h.eq("I'm stuck: give me a hint", learning.step_title(f, p))
    h.has(learning.take_step(f, p).markdown, "**Hint**")
    h.eq(H.NO_FIX, p:help("nil"))
    h.eq("Explain the idea behind this", learning.step_title(f, p))
  end,
}
