-- The pinned jupytext.nvim still uses the removed vim.health.report_* API.
local function check()
    vim.health.start("jupytext.nvim")
    local executable = vim.fn.exepath("jupytext")
    local advice = "Run :Lazy build molten-nvim and restart Neovim."
    if executable == "" then
        vim.health.error("jupytext was not found on PATH", { advice })
        return
    end
    local result = vim.system({ executable, "--version" }, { text = true, timeout = 10000 }):wait()
    if result.code == 0 then
        vim.health.ok(executable .. " " .. vim.trim(result.stdout))
    else
        vim.health.error("jupytext --version failed: " .. vim.trim(result.stderr or ""), { advice })
    end
end

return { check = check }
