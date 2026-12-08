-- Offline checks: nvim --headless --clean -n -i NONE -l tests/notebook_kernel_spec.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
local notebook = require("config.notebook")
local dir = assert(vim.uv.fs_mkdtemp("/tmp/notebook-kernels-XXXXXX"))
local original = { system = vim.system, select = vim.ui.select, notify = vim.notify,
    running = vim.fn.MoltenRunningKernels, cmd = vim.api.nvim_cmd, active = vim.env.VIRTUAL_ENV }
local function tests()
    vim.fn.mkdir(dir .. "/.venv/bin", "p")
    vim.fn.mkdir(dir .. "/notebooks", "p")
    local python = dir .. "/.venv/bin/python"
    assert(vim.uv.fs_symlink(vim.v.progpath, python))
    vim.api.nvim_buf_set_name(0, dir .. "/notebooks/demo.py")
    vim.env.VIRTUAL_ENV = "/nonexistent/active-env"
    vim.b.notebook_python = vim.v.progpath -- An old LSP selection must not hide the local venv.
    assert(notebook.project_python(0) == python, "Nested notebook did not find project venv")
    local choices, choose, launched, notified
    vim.ui.select = function(items, _, callback) choices, choose = items, callback end
    vim.fn.MoltenRunningKernels = function() return { "existing" } end
    vim.api.nvim_cmd = function(command) launched = command end
    vim.notify = function(message) notified = message end
    local check_code, registrations = 0, 0
    vim.system = function(argv, _, callback)
        if argv[1] ~= python then
            callback({ code = 0, stdout = vim.json.encode({
                valid = { spec = { argv = { vim.v.progpath }, display_name = "Valid" } },
                stale = { spec = { argv = { "/missing/venv/bin/python" } } },
                ["nvim-project-old"] = { spec = { argv = { vim.v.progpath } } },
            }) })
        elseif argv[2] == "-c" then
            callback({ code = check_code, stderr = "No module named ipykernel" })
        else
            registrations = registrations + 1
            callback({ code = 0 })
        end
    end
    notebook.init_kernel()
    assert(vim.wait(1000, function() return choices ~= nil end))
    assert(#choices == 3 and choices[1].project and choices[2].name == "valid" and choices[3].shared,
        "Menu must prefer the project and exclude stale/generated kernels")
    choose(nil)
    assert(registrations == 0 and launched == nil, "Cancel must not register/start kernels")
    choose(choices[3])
    assert(vim.deep_equal(launched.args, { "shared", "existing" }))
    launched = nil
    check_code = 1
    choose(choices[1])
    assert(vim.wait(1000, function() return notified ~= nil end))
    assert(notified:find("uv add --dev ipykernel", 1, true))
    assert(registrations == 0 and launched == nil, "Missing ipykernel must not start/register")
    check_code = 0
    choose(choices[1])
    assert(vim.wait(1000, function() return launched ~= nil end))
    assert(registrations == 1 and launched.args[1]:match("^nvim%-project%-"))
    launched = nil
    vim.api.nvim_set_current_buf(vim.api.nvim_create_buf(true, false))
    choose(choices[1])
    assert(launched == nil and registrations == 1, "Switching buffers must cancel a pending selection")
    print("PASS: nested venv, project priority, stale filtering, shared kernels, cancellation and missing ipykernel")
end
local ok, err = xpcall(tests, debug.traceback)
vim.system, vim.ui.select, vim.notify = original.system, original.select, original.notify
vim.fn.MoltenRunningKernels, vim.api.nvim_cmd = original.running, original.cmd
vim.env.VIRTUAL_ENV = original.active
vim.fn.delete(dir, "rf")
if not ok then io.stderr:write(err .. "\n"); vim.cmd("cquit 1") end
vim.cmd("qa!")
