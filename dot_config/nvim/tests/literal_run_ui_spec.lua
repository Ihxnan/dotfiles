-- Run: nvim --headless --clean -n -i NONE -l tests/run_ui_spec.lua
local root = vim.fn.getcwd()
vim.opt.rtp:prepend(root)
local quote = require("config.shell").quote
local scratch = assert(vim.uv.fs_mkdtemp("/tmp/nvim-ui-test-XXXXXX"))
local function plain(text)
    return text:gsub("\27%[[%d;]*m", "")
end
local function tests()
    local ui = root .. "/lua/config/run_ui.sh"
    for _, width in ipairs({ 12, 20, 32, 40, 58, 80, 120 }) do
        local script = table.concat({
            "source " .. quote(ui),
            "_ui_header '' rn '很长的文件名 with spaces.cpp' 'manual .txt' '-DIHXNAN' ', judging, TLE 2s, 12 tests'",
            "_ui_rule ''",
            "_ui_msg '' '[Check] Runtime Error (exit 1) (123 ms)' '[Check] RE 1 123ms'",
            "_ui_msg '' '↳ 数组越界：检查下标是否越界（a[n]、<= n、数组开小）'",
            "_ui_msg '' 'a filename with a combining accent: café.cpp'",
        }, "\n")
        local result = vim.system({ "bash", "-c", script }, { text = true, env = { COLUMNS = tostring(width) } }):wait()
        assert(result.code == 0, result.stderr)
        assert(result.stderr == "", result.stderr)
        for _, line in ipairs(vim.split(plain(result.stdout), "\n", { trimempty = true })) do
            assert(vim.fn.strdisplaywidth(line) < width, string.format("width=%d: %s", width, line))
        end
        assert(result.stdout:find(string.rep("─", width - 1), 1, true), "Separator ignored terminal width")
        local text = plain(result.stdout):gsub("%s", "")
        assert(text:find("RE1", 1, true) or text:find("RuntimeError", 1, true), "Verdict lost its status")
    end

    -- Real PTY resize: separators printed after a resize must use the new width.
    vim.o.columns = 180
    local run = require("config.run")
    local ready, proceed = scratch .. "/ready", scratch .. "/proceed"
    local job = run.run_script({
        "_ui_rule ''", "touch " .. quote(ready),
        "while [ ! -f " .. quote(proceed) .. " ]; do sleep 0.02; done",
        "_ui_rule ''", run.e("[Done] All operations completed", run.C.green, false, "[Done]"),
        "printf 'RAW-PROGRAM-OUTPUT\\n'",
    })
    local buf, win = vim.api.nvim_get_current_buf(), vim.api.nvim_get_current_win()
    assert(vim.wait(5000, function() return vim.fn.filereadable(ready) == 1 end))
    local before = vim.api.nvim_win_get_width(win)
    vim.api.nvim_win_set_width(win, 24)
    assert(vim.wait(1000, function() return vim.api.nvim_win_get_width(win) == 24 end))
    -- Give Neovim's terminal resize callback an event-loop turn before printing.
    vim.wait(100, function() return false end)
    vim.fn.writefile({}, proceed)
    assert(vim.fn.jobwait({ job }, 5000)[1] == 0)
    vim.wait(100, function() return false end)
    local output = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
    assert(output:find(string.rep("─", 23), 1, true), "PTY resize did not update the separator")
    assert(output:find("RAW-PROGRAM-OUTPUT", 1, true), "Program stdout changed")
    assert(before > 24)
    print("PASS: narrow/wide layouts, CJK/combining widths, compact verdicts, live PTY resize, raw stdout")
end
local ok, err = xpcall(tests, debug.traceback)
vim.fn.delete(scratch, "rf")
if not ok then
    io.stderr:write(err .. "\n")
    vim.cmd("cquit 1")
end
vim.cmd("qa!")
