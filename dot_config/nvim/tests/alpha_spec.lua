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
local function tests()
    vim.api.nvim_win_get_width = function() return current_width end
    vim.api.nvim_win_get_height = function() return 50 end
    local spec = dofile("lua/plugins/alpha.lua")[1]
    local dashboard = spec.opts()
    spec.config(nil, dashboard)
    for _, size in ipairs({ 40, 60, 80, 120, 140, 180, 240 }) do
        current_width = size
        local buttons, sidebar = 0, false
        for _, row in ipairs(dashboard.opts.layout[1].val()) do
            if type(row.val) == "string" then
                assert(vim.fn.strdisplaywidth(row.val) <= size, row.val)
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
    vim.api.nvim_win_get_width, vim.api.nvim_win_get_height = width, height
    require("alpha").start(false)
    vim.cmd("AlphaRedraw")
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
