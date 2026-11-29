-- Run: nvim --headless --clean -n -i NONE -l tests/config_spec.lua
local root = vim.fn.getcwd()
vim.o.columns = 240
vim.opt.rtp:prepend(root)
vim.opt.rtp:append(root .. "/after")
local scratch = assert(vim.uv.fs_mkdtemp("/tmp/nvim-config-test-XXXXXX"))
local plugins = vim.fn.stdpath("data") .. "/lazy"
local prettierd = vim.fn.stdpath("data") .. "/mason/bin/prettierd"
local old_runtime_dir = vim.env.XDG_RUNTIME_DIR
local function plugin(name)
    local path = plugins .. "/" .. name
    assert(vim.fn.isdirectory(path) == 1, "Missing installed dependency: " .. name)
    vim.opt.rtp:prepend(path)
end
local function write(path, lines)
    vim.fn.mkdir(vim.fs.dirname(path), "p")
    vim.fn.writefile(lines, path)
end
local function open(path, ft)
    vim.cmd("edit " .. vim.fn.fnameescape(path))
    vim.bo.filetype = ft
end
local function terminal_result(job, buf, expected)
    assert(vim.fn.jobwait({ job }, 30000)[1] == (expected or 0), "Unexpected runner exit status")
    vim.wait(100, function() return false end, 10)
    return table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
end
local function run_mapping(lhs)
    vim.cmd("only")
    local callback = assert(vim.fn.maparg(lhs, "n", false, true).callback)
    callback()
    return vim.b.terminal_job_id, vim.api.nvim_get_current_buf()
end
local function tests()
    for _, path in ipairs(vim.fn.globpath(root, "**/*.lua", false, true)) do
        assert(loadfile(path))
    end
    local toolchain = require("config.toolchain")
    local params = { rootUri = vim.uri_from_fname(vim.fn.expand("~/WorkSpace/task")) }
    vim.bo.filetype = "cpp"
    toolchain.clangd_before_init(params, {})
    assert(params.initializationOptions.fallbackFlags[1] == "-std=gnu++20")
    params = { rootUri = vim.uri_from_fname(scratch) }
    toolchain.clangd_before_init(params, {})
    assert(params.initializationOptions == nil, "Fallback leaked into unrelated project")
    vim.api.nvim_buf_set_name(0, vim.fn.expand("~/WorkSpace/standalone.cpp"))
    params = {}
    toolchain.clangd_before_init(params, {})
    assert(params.initializationOptions.fallbackFlags[1] == "-std=gnu++20")
    vim.api.nvim_buf_set_name(0, "")
    assert(select(1, toolchain.compiler("c")) == "gcc")

    plugin("conform.nvim")
    local formatter = dofile(root .. "/lua/plugins/formatter.lua")[1]
    formatter.opts.formatters.prettierd.command = prettierd
    vim.env.XDG_RUNTIME_DIR = scratch
    require("conform").setup(formatter.opts)
    local json_file = scratch .. "/format.json"
    write(json_file, { '{"answer":42}' })
    open(json_file, "json")
    local format_error
    require("conform").format({ async = false, timeout_ms = 10000 }, function(err) format_error = err end)
    assert(format_error == nil, vim.inspect(format_error))
    assert(vim.api.nvim_get_current_line() == '{ "answer": 42 }', "prettierd did not format JSON")
    vim.bo.modified = false

    plugin("nvim-web-devicons")
    plugin("render-markdown.nvim")
    local md = dofile(root .. "/lua/plugins/markdown.lua")
    require("render-markdown").setup(md.opts)
    local errors = require("render-markdown.state").validate()
    assert(#errors == 0, vim.inspect(errors))

    plugin("nvim-treesitter")
    local treesitter = require("nvim-treesitter")
    local install, get_installed = treesitter.install, treesitter.get_installed
    local requested
    treesitter.get_installed = function() return {} end
    treesitter.install = function(languages)
        requested = languages
        return { await = function(_, callback) callback(nil, true) end }
    end
    dofile(root .. "/lua/plugins/nvim-treesitter.lua").config()
    treesitter.install = install
    treesitter.get_installed = get_installed
    assert(vim.list_contains(requested, "cpp"))
    assert(vim.filetype.match({ filename = "test.cu" }) == "cpp")
    vim.cmd("enew")
    assert(pcall(vim.treesitter.start, 0, "cpp"), "C++ highlighter cannot load installed parser")

    plugin("live-preview.nvim")
    local preview = dofile(root .. "/lua/plugins/live-preview.lua")
    preview.config(nil, preview.opts)
    assert(type(require("livepreview.config").config) == "table")

    local paths = require("config.paths")
    paths.DATA_ROOT = scratch .. "/data"
    local run = require("config.run")
    local src = scratch .. "/source with space's.cpp"
    write(src, {
        "#include <iostream>",
        "#include <source_location>",
        "int main() { int x; std::cin >> x; std::cout << x * 2 << '\\n'; }",
    })
    open(src, "cpp")
    for i = 1, 2 do
        write(paths.in_file(nil, i), { tostring(i) })
        write(paths.out_file(nil, i), { tostring(i * 2) })
    end
    write(scratch .. "/a.out", { "preserve existing executable" })
    vim.cmd("cd " .. vim.fn.fnameescape(scratch))
    local job, buf = run_mapping("rc")
    local output = terminal_result(job, buf)
    assert(output:find("All tests passed", 1, true), output)
    assert(vim.fn.readfile(scratch .. "/a.out")[1] == "preserve existing executable")

    local c_src = scratch .. "/plain.c"
    write(c_src, { "#include <stdio.h>", "int main(void) { int n; scanf(\"%d\", &n); printf(\"%d\\n\", n + 1); }" })
    open(c_src, "c")
    write(paths.in_file(nil, 1), { "4" })
    write(paths.out_file(nil, 1), { "5" })
    job, buf = run_mapping("rc")
    output = terminal_result(job, buf)
    assert(output:find("Accepted", 1, true), output)
    assert(output:find("gcc -std=gnu17", 1, true), output)

    open(c_src, "c")
    write(c_src, { "int main(void) { return 7; }" })
    vim.cmd("edit!")
    job, buf = run_mapping("rl")
    output = terminal_result(job, buf, 7)
    assert(output:find("Runtime Error (exit 7)", 1, true), output)
    assert(not output:find("[Done]", 1, true), output)
    open(c_src, "c")
    write(paths.txt_file(), { "input" })
    job, buf = run_mapping("rn")
    output = terminal_result(job, buf, 7)
    assert(not output:find("[Done]", 1, true), output)
    open(c_src, "c")
    write(c_src, { "this is invalid C" })
    vim.cmd("edit!")
    job, buf = run_mapping("rl")
    output = terminal_result(job, buf, 1)
    assert(output:find("Compilation failed", 1, true), output)

    local py = scratch .. "/failure.py"
    write(py, { "raise RuntimeError('expected regression test failure')" })
    open(py, "python")
    write(paths.in_file(nil, 1), { "1" })
    write(paths.out_file(nil, 1), { "2" })
    write(scratch .. "/__pycache__/keep", { "keep" })
    job, buf = run_mapping("rc")
    output = terminal_result(job, buf, 1)
    assert(output:find("Runtime Error", 1, true), output)
    assert(vim.fn.filereadable(scratch .. "/__pycache__/keep") == 1)

    -- Two jobs must have separate artifacts even when started by one Neovim instance.
    local first = scratch .. "/first"
    local second = scratch .. "/second"
    local job1 = run.run_script({ "printf one > " .. run.executable, "sleep 0.1", "cat " .. run.executable .. " > " .. vim.fn.shellescape(first) })
    local job2 = run.run_script({ "printf two > " .. run.executable, "cat " .. run.executable .. " > " .. vim.fn.shellescape(second) })
    local status = vim.fn.jobwait({ job1, job2 }, 5000)
    assert(status[1] == 0 and status[2] == 0)
    assert(vim.fn.readfile(first)[1] == "one" and vim.fn.readfile(second)[1] == "two")

    -- Exercise ownership handling without opening a real listening socket.
    local companion = require("config.companion")
    local new_tcp = vim.uv.new_tcp
    local closed = false
    vim.uv.new_tcp = function()
        return {
            bind = function() return nil, "EADDRINUSE" end,
            close = function() closed = true end,
        }
    end
    companion.start(true)
    vim.uv.new_tcp = new_tcp
    assert(closed and companion._server == nil and companion._last_error == "EADDRINUSE")
    vim.g.companion_autostart = false
    companion.setup()
    assert(vim.fn.exists(":CompanionStart") == 2)
    open(src, "cpp")
    companion.handle(vim.json.encode({ name = "fixture", tests = { { input = "4", output = "8" } } }))
    assert(vim.fn.readfile(paths.in_file(nil, 1))[1] == "4")
    assert(vim.fn.filereadable(paths.in_file(nil, 2)) == 0, "Stale samples survived")
    print("PASS: syntax, formatting, plugin schema/APIs, toolchain scope, C++20/C17 samples, Python RE, concurrent jobs, Companion ownership")
end
local ok, err = xpcall(tests, debug.traceback)
vim.system({ prettierd, "stop" }, { env = { XDG_RUNTIME_DIR = scratch } }):wait()
vim.env.XDG_RUNTIME_DIR = old_runtime_dir
vim.fn.chdir(root)
vim.fn.delete(scratch, "rf")
if not ok then
    io.stderr:write(err .. "\n")
    vim.cmd("cquit 1")
end
vim.cmd("qa!")
