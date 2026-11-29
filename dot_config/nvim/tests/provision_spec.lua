-- Run: nvim --headless --clean -n -i NONE -l tests/provision_spec.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
local function tests()
    local installed, cli, enabled, callbacks = {}, false, {}, {}
    local installs, highlights = 0, 0
    local provision = require("config.provision")
    local executable = vim.fn.executable
    vim.fn.executable = function(command)
        if command == "tree-sitter" then return cli and 1 or 0 end
        if command == "/missing/server" then return cli and 1 or 0 end
        return 1
    end
    package.loaded["nvim-treesitter"] = {
        setup = function() end,
        get_installed = function() return installed end,
        install = function(languages, opts)
            installs = installs + 1
            assert(opts.max_jobs == 2)
            return { await = function(_, callback)
                callbacks[#callbacks + 1] = function(success)
                    if success then installed = languages end
                    callback(nil, success)
                end
            end }
        end,
    }
    provision.highlight = function() highlights = highlights + 1 end
    provision.setup_treesitter()
    assert(vim.treesitter.language.get_lang("jsonc") == "json")
    assert(installs == 0, "Parser installation started before the CLI was available")
    cli = true
    vim.api.nvim_exec_autocmds("User", { pattern = "MasonToolsUpdateCompleted" })
    provision.install_parsers()
    assert(installs == 1, "Concurrent duplicate installation")
    callbacks[1](false)
    vim.wait(100, function() return not provision.installing end)
    provision.install_parsers()
    assert(installs == 2, "Failed installation was not retryable")
    callbacks[2](true)
    vim.wait(100, function() return not provision.installing end)
    assert(highlights > 0, "Open buffers were not highlighted after installation")
    provision.install_parsers()
    assert(installs == 2, "Already installed parsers were downloaded again")

    local config, enable = vim.lsp.config, vim.lsp.enable
    local registered = {}
    vim.lsp.config = function(name) registered[name] = true end
    vim.lsp.enable = function(name) enabled[#enabled + 1] = name end
    cli = false
    provision.setup_servers({ test_ls = { cmd = { "/missing/server" } } })
    assert(registered.test_ls and #enabled == 0, "Missing server launched prematurely")
    cli = true
    vim.api.nvim_exec_autocmds("User", { pattern = "MasonToolsUpdateCompleted" })
    assert(enabled[1] == "test_ls", "Installed server was not enabled automatically")
    vim.lsp.config, vim.lsp.enable = config, enable
    vim.fn.executable = executable
    print("PASS: fresh-install sequencing, async highlighting, retries, idempotency, post-install LSP activation")
end
local ok, err = xpcall(tests, debug.traceback)
if not ok then
    io.stderr:write(err .. "\n")
    vim.cmd("cquit 1")
end
vim.cmd("qa!")
