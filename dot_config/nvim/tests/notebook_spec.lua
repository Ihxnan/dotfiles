-- Run: nvim --headless --clean -n -i NONE -l tests/notebook_spec.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
local notebook = require("config.notebook")
local function tests()
    local lines = { "# %%", "x = 4", "print(x)", "# %% [markdown]", "# Notes", "# %%", "print(x + 1)" }
    assert(vim.deep_equal({ notebook.cell(lines, 1) }, { 2, 3, false }))
    assert(vim.deep_equal({ notebook.cell(lines, 5) }, { 5, 5, true }))
    assert(vim.deep_equal({ notebook.cell(lines, 7) }, { 7, 7, false }))
    assert(vim.deep_equal({ notebook.cell({ "# %%", "# %%" }, 1) }, { 2, 1, false }))
    assert(vim.deep_equal({ notebook.cell({ "x = 1" }, 1) }, { 1, 1, false }))
    assert(vim.deep_equal(notebook.cells(lines), { { 2, 3 }, { 7, 7 } }))
    assert(vim.deep_equal(notebook.cells(lines, 4), { { 2, 3 } }))
    assert(vim.deep_equal(notebook.cells(lines, 1), { { 2, 3 } }))
    assert(vim.deep_equal(notebook.cells({ "# %%", "", "# %%", "x = 1" }), { { 4, 4 } }))
    local python = vim.fn.exepath("python3")
    notebook.prepare()
    assert(python == "" or vim.fn.exepath("python3") == python, "Notebook tools shadowed python3")
    local path = vim.env.PATH
    notebook.prepare()
    assert(vim.env.PATH == path)
    assert(vim.g.python3_host_prog == notebook.environment .. "/bin/python")
    local system, clients = vim.system, vim.lsp.get_clients
    local settings
    local client = { config = { settings = { python = { analysis = { typeCheckingMode = "basic" } } } },
        notify = function(_, _, params) settings = params.settings end }
    vim.lsp.get_clients = function() return { client } end
    vim.system = function(_, _, callback)
        callback({ code = 0, stdout = vim.json.encode({ vim.v.progpath, "-m", "ipykernel_launcher" }) })
    end
    notebook.sync_kernel(0, "test-kernel")
    assert(vim.wait(100, function() return settings ~= nil end))
    assert(settings.python.pythonPath == vim.v.progpath)
    assert(settings.python.analysis.typeCheckingMode == "basic")
    assert(client.settings == client.config.settings, "workspace/configuration reads client.settings")
    vim.system, vim.lsp.get_clients = system, clients
    vim.g.mapleader = " "
    notebook.setup()
    vim.bo.filetype = "python"
    assert(vim.fn.maparg("\\jr", "n") == "") -- Global mappings remain untouched.
    vim.api.nvim_exec_autocmds("FileType", { pattern = "python" })
    assert(type(vim.fn.maparg(" jr", "n", false, true).callback) == "function")
    vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
    local evaluate, called = vim.fn.MoltenEvaluateRange, nil
    vim.fn.MoltenEvaluateRange = function(first, last) called = { first, last } end
    vim.api.nvim_win_set_cursor(0, { 5, 0 })
    notebook.run_cell()
    assert(called == nil, "Markdown must not execute")
    vim.api.nvim_win_set_cursor(0, { 2, 0 })
    notebook.run_cell()
    assert(vim.deep_equal(called, { 2, 3 }))
    local running, batches = vim.fn.MoltenRunningKernels, {}
    vim.fn.MoltenRunningKernels = function(local_only) assert(local_only); return { "project" } end
    vim.fn.MoltenEvaluateRange = function(...) batches[#batches + 1] = { ... } end
    notebook.run_cells(true)
    assert(vim.deep_equal(batches, { { "project", 2, 3 } }))
    batches = {}
    notebook.run_cells(false)
    assert(vim.deep_equal(batches, { { "project", 2, 3 }, { "project", 7, 7 } }))
    vim.fn.MoltenRunningKernels = function() return {} end
    batches = {}
    notebook.run_cells(false)
    assert(#batches == 0)
    vim.fn.MoltenRunningKernels = running
    vim.fn.MoltenEvaluateRange = evaluate
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    notebook.move(1)
    assert(vim.api.nvim_win_get_cursor(0)[1] == 4)
    notebook.move(-1)
    assert(vim.api.nvim_win_get_cursor(0)[1] == 1)
    local temp = vim.fn.tempname() .. ".ipynb"
    vim.cmd("NotebookNew " .. vim.fn.fnameescape(temp))
    local data = vim.json.decode(table.concat(vim.fn.readfile(temp), "\n"))
    assert(data.metadata.kernelspec.language == "python" and data.cells[1].cell_type == "code")
    assert(not pcall(vim.cmd, "NotebookNew " .. vim.fn.fnameescape(temp)))
    vim.fn.delete(temp)
    print("PASS: notebook cells, Markdown guard, navigation, provider, mappings and new file protection")
end
local ok, err = xpcall(tests, debug.traceback)
if not ok then io.stderr:write(err .. "\n"); vim.cmd("cquit 1") end
vim.cmd("qa!")
