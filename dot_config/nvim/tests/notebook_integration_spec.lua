-- Requires installed plugins/tools. Kernel sockets require a sandbox allowing local binds.
-- nvim --headless --clean -n -i NONE -l tests/notebook_integration_spec.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
vim.opt.rtp:prepend(vim.fn.stdpath("data") .. "/site")
local notebook = require("config.notebook")
notebook.prepare()
local plugins = vim.fn.stdpath("data") .. "/lazy"
for _, name in ipairs({ "molten-nvim", "jupytext.nvim", "conform.nvim" }) do vim.opt.rtp:prepend(plugins .. "/" .. name) end
vim.cmd("runtime plugin/rplugin.vim")
-- --clean deliberately skips the user's remote-plugin manifest.
vim.cmd.source(vim.fn.stdpath("data") .. "/rplugin.vim")
vim.g.molten_image_provider = "none" -- Headless checks exercise real kernel/text output.
vim.g.molten_auto_open_output = false
vim.g.molten_virt_text_output = true
vim.g.molten_tick_rate = 50
vim.g.mapleader = " "
notebook.setup()
notebook.setup_jupytext({ style = "percent" })
local dir = assert(vim.uv.fs_mkdtemp("/tmp/notebook-integration-XXXXXX"))
-- Reuse installed dependencies through a temporary project-local venv path.
assert(vim.uv.fs_symlink(notebook.environment, dir .. "/.venv"))
local project_kernel = "nvim-project-" .. vim.fn.sha256(dir .. "/.venv/bin/python"):sub(1, 16)
local select = vim.ui.select
local function tests()
    assert(vim.fn.has("python3") == 1, "Python provider is unavailable")
    assert(vim.fn.exists(":MoltenInit") == 2, "Rebuild Molten and restart Neovim")
    vim.fn.writefile({ "# A real source file; must never be overwritten" }, dir .. "/demo.py")
    vim.cmd("NotebookNew " .. dir .. "/demo.ipynb")
    assert(vim.bo.filetype == "python")
    assert(table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n"):find("# %%", 1, true))
    local lines = { "# %%", "x = 40", "print(x + 2)", "", "# %%", "print(x + 3)" }
    vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
    local formatter = dofile("lua/plugins/formatter.lua")[1].opts
    formatter.formatters.black.command = vim.fn.stdpath("data") .. "/mason/bin/black"
    require("conform").setup(formatter)
    assert(vim.deep_equal(formatter.formatters_by_ft.python(0), { "black" }))
    local format_error
    require("conform").format({ async = false, timeout_ms = 10000 }, function(err) format_error = err end)
    assert(format_error == nil, vim.inspect(format_error))
    vim.cmd.write()
    assert(vim.fn.readfile(dir .. "/demo.py")[1]:find("real source", 1, true))
    local ready = false
    vim.api.nvim_create_autocmd("User", { pattern = "MoltenKernelReady", callback = function() ready = true end })
    vim.ui.select = function(choices, _, callback)
        assert(choices[1].project, "Project venv must be the first kernel option")
        callback(choices[1])
    end
    notebook.init_kernel()
    assert(vim.wait(15000, function() return ready end, 50), "Kernel did not become ready")
    vim.ui.select = select
    assert(vim.wait(5000, function()
        return vim.b.notebook_python == dir .. "/.venv/bin/python"
    end, 50), "Project kernel interpreter did not reach Pyright")
    vim.api.nvim_win_set_cursor(0, { 2, 0 })
    notebook.run_cell()
    local function output_contains(expected)
        return vim.wait(15000, function()
            for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(0, -1, 0, -1, { details = true })) do
                if vim.inspect(mark[4]):find(expected, 1, true) then return true end
            end
            return false
        end, 50)
    end
    assert(output_contains("42"), "First cell output missing")
    vim.api.nvim_win_set_cursor(0, { 6, 0 })
    notebook.run_cell()
    assert(output_contains("43"), "Kernel state was not preserved")
    vim.api.nvim_win_set_cursor(0, { 2, 0 })
    notebook.run_cells(true)
    assert(output_contains("42"), "Run-to-current output missing")
    notebook.run_cells(false)
    assert(output_contains("43"), "Batch execution lost the final cell output")
    notebook.save_output()
    local saved = vim.json.decode(table.concat(vim.fn.readfile(dir .. "/demo.ipynb"), "\n"))
    assert(#saved.cells == 2)
    assert(vim.inspect(saved.cells[1].outputs):find("42", 1, true), "Export missing first output")
    assert(vim.inspect(saved.cells[2].outputs):find("43", 1, true), "Export missing second output")
    vim.cmd("MoltenDeinit")
    vim.cmd("edit " .. dir .. "/demo.py")
    vim.cmd("edit " .. dir .. "/demo.ipynb")
    assert(vim.bo.filetype == "python")
    vim.cmd("MoltenInit python3")
    vim.cmd("MoltenImportOutput")
    assert(output_contains("43"), "Saved output could not be imported")
    vim.cmd("MoltenDeinit")
    print("PASS: project venv discovery/registration, interpreter sync, real kernel, ipynb round trip and sibling protection")
end
local ok, err = xpcall(tests, debug.traceback)
vim.ui.select = select
pcall(vim.cmd, "MoltenDeinit")
vim.fn.delete(notebook.environment .. "/share/jupyter/kernels/" .. project_kernel, "rf")
vim.cmd("silent! %bwipeout!")
vim.fn.delete(dir, "rf")
if not ok then io.stderr:write(err .. "\n"); vim.cmd("cquit 1") end
vim.cmd("qa!")
