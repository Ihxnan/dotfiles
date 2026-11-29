-- Run: nvim --headless --clean -n -i NONE -l tests/dashboard_quote_spec.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
local system, executable, new_timer = vim.system, vim.fn.executable, vim.uv.new_timer
local function tests()
    vim.fn.executable = function() return 1 end
    local calls, updates, complete = 0, 0
    vim.system = function(args, _, callback)
        calls = calls + 1
        assert(args[#args] == "https://dummyjson.com/quotes/random")
        complete = callback
    end
    local quote = require("config.dashboard_quote")
    quote.fetch(function() updates = updates + 1 end)
    quote.fetch()
    assert(calls == 1, "Overlapping requests must be skipped")
    complete({ code = 0, stdout = vim.json.encode({ quote = "  Keep\n going. ", author = "Someone" }) })
    assert(vim.wait(100, function() return updates == 1 end))
    assert(quote.get() == "Keep going. — Someone")
    for _, result in ipairs({ { code = 1 }, { code = 0, stdout = "invalid" },
        { code = 0, stdout = '{"quote":false}' } }) do
        local previous = quote.get()
        quote.fetch(function() updates = updates + 1 end)
        complete(result)
        local expected = updates + 1
        assert(vim.wait(100, function() return updates == expected end))
        assert(quote.get() ~= previous)
    end
    vim.fn.executable = function() return 0 end
    package.loaded["config.dashboard_quote"] = nil
    quote = require("config.dashboard_quote")
    local seen = { [quote.get()] = true }
    for _ = 1, 23 do
        quote.fetch()
        assert(not seen[quote.get()], "Fallback pool must not repeat before exhaustion")
        seen[quote.get()] = true
    end
    local tick, closed, visible = nil, 0, true
    vim.uv.new_timer = function()
        return {
            start = function(_, delay, interval, callback)
                assert(delay == 10000 and interval == 10000)
                tick = callback
            end,
            stop = function() end,
            close = function() closed = closed + 1 end,
        }
    end
    quote.start(function() updates = updates + 1 end, function() return visible end)
    local previous = updates
    tick()
    assert(vim.wait(100, function() return updates == previous + 1 end))
    visible = false
    tick()
    vim.wait(20)
    assert(updates == previous + 1, "Hidden dashboard must skip requests")
    quote.start(nil, function() return visible end)
    assert(closed == 1, "Restart must close old timer")
    quote.stop()
    assert(closed == 2)
    print("PASS: quote parsing, overlap guard, offline rotation, 10s timer and visibility")
end
local ok, err = xpcall(tests, debug.traceback)
vim.system, vim.fn.executable, vim.uv.new_timer = system, executable, new_timer
if not ok then io.stderr:write(err .. "\n"); vim.cmd("cquit 1") end
vim.cmd("qa!")
