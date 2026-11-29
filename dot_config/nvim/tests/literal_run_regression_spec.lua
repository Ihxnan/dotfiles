-- Run: nvim --headless --clean -n -i NONE -l tests/run_regression_spec.lua
local root = vim.fn.getcwd()
vim.opt.rtp:prepend(root)
vim.o.columns = 300
local scratch = assert(vim.uv.fs_mkdtemp("/tmp/nvim-run-regression-XXXXXX"))
local paths = require("config.paths")
paths.DATA_ROOT = scratch .. "/data"
require("config.run")
local function write(file, lines)
    vim.fn.mkdir(vim.fs.dirname(file), "p")
    vim.fn.writefile(lines, file)
end
local function source(name, lines)
    local file = scratch .. "/" .. name
    write(file, lines)
    vim.cmd("edit " .. vim.fn.fnameescape(file))
    vim.bo.filetype = "python"
    return vim.api.nvim_get_current_buf()
end
local function run(lhs, expected)
    vim.cmd("only")
    vim.fn.maparg(lhs, "n", false, true).callback()
    local buf = vim.api.nvim_get_current_buf()
    local status = vim.fn.jobwait({ assert(vim.b.terminal_job_id) }, 10000)[1]
    assert(status == expected, "Expected exit " .. expected .. ", got " .. status)
    vim.wait(50, function() return false end)
    return table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
end
local function tests()
    local src = source("mixed.py", {
        "import sys, time", "n = int(input())", "if n == 2: sys.exit(7)",
        "if n == 3: time.sleep(4)", "print(n)",
    })
    write(paths.in_file(0, 1), { "1" })
    write(paths.out_file(0, 1), { "1" })
    write(paths.in_file(0, 2), { "2" })
    local text = run("rc", 1)
    assert(text:find("Runtime Error (exit 7)", 1, true), text)
    assert(not text:find("All tests passed", 1, true), text)
    vim.api.nvim_set_current_buf(src)
    write(paths.in_file(0, 2), { "3" })
    text = run("rd", 1)
    assert(text:find("TLE", 1, true) and not text:find("All tests passed", 1, true), text)
    vim.api.nvim_set_current_buf(src)
    write(paths.in_file(0, 2), { "4" })
    text = run("rc", 0)
    assert(text:find("1 unverified", 1, true) and not text:find("All tests passed", 1, true), text)
    vim.api.nvim_set_current_buf(src)
    vim.fn.delete(paths.out_file(0, 1))
    write(paths.in_file(0, 2), { "2" })
    text = run("rc", 1)
    assert(text:find("Runtime Error", 1, true), text)

    src = source("failure.py", { "import sys", "sys.exit(7)" })
    text = run("rl", 7)
    assert(text:find("Runtime Error (exit 7)", 1, true), text)
    assert(not text:find("[Done]", 1, true), text)
    vim.api.nvim_set_current_buf(src)
    write(paths.txt_file(), { "input" })
    text = run("rn", 7)
    assert(not text:find("[Done]", 1, true), text)
    source("syntax.py", { "this is invalid python !" })
    text = run("rl", 1)
    assert(text:find("Syntax error", 1, true), text)

    src = source("clipboard.py", { "print(input())" })
    local manual = paths.txt_file()
    write(manual, { "old input" })
    local getreg = vim.fn.getreg
    vim.fn.getreg = function() return "" end
    vim.fn.maparg("rp", "n", false, true).callback()
    vim.wait(100, function() return false end)
    assert(vim.api.nvim_get_current_buf() == src, "Empty clipboard started a runner")
    assert(vim.fn.readfile(manual)[1] == "old input")
    vim.fn.getreg = function() return "fresh input" end
    local io_open = io.open
    io.open = function() return nil, "simulated write failure" end
    vim.fn.maparg("rp", "n", false, true).callback()
    io.open = io_open
    assert(vim.api.nvim_get_current_buf() == src, "Write failure started a runner")
    text = run("rp", 0)
    vim.fn.getreg = getreg
    assert(text:find("fresh input", 1, true), text)

    local a = source("contest1/round/A.cpp", { "// A" })
    local first = paths.in_file(a, 1)
    local b = source("contest2/round/A.cpp", { "// B" })
    assert(first ~= paths.in_file(b, 1), "Different project paths collided")
    local c = source("contest1/round/A.c", { "// C" })
    assert(first ~= paths.in_file(c, 1), "Different extensions collided")

    local legacy = paths.DATA_ROOT .. "/legacy"
    write(legacy .. "/old.1.in", { "legacy input" })
    write(legacy .. "/old.txt", { "legacy manual" })
    local old = source("one/legacy/old.cpp", { "// legacy" })
    assert(vim.fn.readfile(paths.in_file(old, 1))[1] == "legacy input")
    assert(vim.fn.readfile(paths.txt_file(old))[1] == "legacy manual")
    assert(vim.fn.filereadable(legacy .. "/old.1.in") == 1, "Legacy backup removed")
    paths.clear_tests(old)
    assert(vim.fn.filereadable(paths.in_file(old, 1)) == 0, "Deleted legacy test resurrected")
    local other = source("two/legacy/old.cpp", { "// different project" })
    assert(vim.fn.filereadable(paths.in_file(other, 1)) == 0, "Ambiguous legacy tests assigned twice")
    print("PASS: missing answers RE/TLE/unverified, exit codes, rp guards, path isolation and legacy migration")
end
local ok, err = xpcall(tests, debug.traceback)
vim.fn.delete(scratch, "rf")
if not ok then io.stderr:write(err .. "\n"); vim.cmd("cquit 1") end
vim.cmd("qa!")
