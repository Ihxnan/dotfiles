-- Run: nvim --headless --clean -n -i NONE -l tests/alpha_spec.lua
vim.opt.rtp:prepend(vim.fn.stdpath("data") .. "/lazy/alpha-nvim")
vim.opt.rtp:prepend(vim.fn.getcwd())
-- Dashboard rendering tests stay offline.
package.loaded["config.dashboard_quote"] = {
    get = function() return string.rep("A long English quotation ", 12) end,
    start = function() end,
}
package.loaded.lazy = { stats = function() return { count = 38, startuptime = 42 } end }
local width = vim.api.nvim_win_get_width
local height = vim.api.nvim_win_get_height
local current_width = 180
local current_height = 50
local function tests()
    vim.api.nvim_win_get_width = function() return current_width end
    vim.api.nvim_win_get_height = function() return current_height end
    local spec = dofile("lua/plugins/alpha.lua")[1]
    local dashboard = spec.opts()
    spec.config(nil, dashboard)
    for _, size in ipairs({ 40, 60, 80, 120, 140, 180, 240 }) do
        current_width = size
        local buttons, sidebar = 0, false
        for _, row in ipairs(dashboard.opts.layout[1].val()) do
            if type(row.val) == "string" then
                assert(vim.fn.strdisplaywidth(row.val) <= size, row.val)
                assert(vim.fn.strdisplaywidth(row.val) <= (size >= 140 and 136 or 66), "Dashboard is too wide")
                sidebar = sidebar or row.val:find("RUN CONTROL", 1, true) ~= nil
            end
            if row.type == "button" then
                buttons = buttons + 1
                assert(row.opts.keymap)
                if type(row.opts.keymap[3]) == "function" then
                    assert(row.on_press == row.opts.keymap[3])
                end
            end
        end
        assert(buttons == 11)
        assert(sidebar == (size >= 140))
    end
    for _, size in ipairs({ 80, 180 }) do
        current_width = size
        for _, rows in ipairs({ 32, 40, 50, 60, 80 }) do
            current_height = rows
            local positions = {}
            for i, row in ipairs(dashboard.opts.layout[1].val()) do
                if row.type == "button" then positions[#positions + 1] = i end
            end
            local spacing = positions[2] - positions[1]
            for _, i in ipairs({ 2, 4, 5, 7, 8, 9, 10 }) do
                assert(positions[i + 1] - positions[i] == spacing, "Uneven item spacing")
            end
            assert(positions[4] - positions[3] == positions[7] - positions[6], "Uneven group spacing")
        end
    end
    current_width = 180
    local companion = package.loaded["config.companion"]
    for _, state in ipairs({
        { _server = true, PORT = 27121, label = "LISTENING" },
        { _last_error = "EADDRINUSE", PORT = 27121, label = "PORT IN USE" },
        { _last_error = "EACCES", PORT = 27121, label = "ERROR" },
        { PORT = 27121, label = "STOPPED" },
    }) do
        package.loaded["config.companion"] = state
        local rendered = {}
        for _, row in ipairs(dashboard.opts.layout[1].val()) do
            if type(row.val) == "string" then rendered[#rendered + 1] = row.val end
        end
        local content = table.concat(rendered, "\n")
        assert(content:find(state.label, 1, true))
        assert(content:find("PORT 27121", 1, true))
    end
    package.loaded["config.companion"] = companion
    vim.api.nvim_win_get_width, vim.api.nvim_win_get_height = width, height
    require("alpha").start(false)
    vim.cmd("AlphaRedraw")
    dashboard.focus()
    local selected = vim.api.nvim_buf_get_extmarks(0, vim.api.nvim_create_namespace("AlphaFocus"), 0, -1, { details = true })
    assert(#selected == 1 and selected[1][4].hl_group == "AlphaSelected", "Selected entry highlight missing")
    assert(selected[1][4].end_col > selected[1][3])
    for _, key in ipairs({ "f", "r", "n", "tc", "tp", "td", "c", "p", "s", "l", "q" }) do
        assert(vim.fn.maparg(key, "n", false, true).buffer == 1, key)
    end
    local input = vim.fn.input
    vim.fn.input = function() return "/tmp/alpha filename with spaces.cpp" end
    vim.fn.maparg("n", "n", false, true).callback()
    vim.fn.input = input
    assert(vim.api.nvim_buf_get_name(0) == "/tmp/alpha filename with spaces.cpp")
    vim.api.nvim_exec_autocmds("ColorScheme", {})
    assert(vim.api.nvim_get_hl(0, { name = "AlphaLogo6" }).fg == 0x86d8ed)
    print("PASS: responsive dashboard 40–240 columns, sidebars, rendering, actions and theme restoration")
end
local ok, err = xpcall(tests, debug.traceback)
vim.api.nvim_win_get_width, vim.api.nvim_win_get_height = width, height
if not ok then io.stderr:write(err .. "\n"); vim.cmd("cquit 1") end
vim.cmd("qa!")
