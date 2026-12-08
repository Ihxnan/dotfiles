local M = {}

function M.width()
    return math.min(88, math.max(32, math.floor(vim.o.columns * 0.42)))
end

function M.setup()
    local function highlights()
        -- Leave terminal text colors to Codex and the existing ANSI palette.
        vim.api.nvim_set_hl(0, "CodexPanel", { bg = "NONE" })
        vim.api.nvim_set_hl(0, "CodexBorder", { fg = "#3b5278", bg = "NONE" })
    end
    local function refresh(resize)
        for _, win in ipairs(vim.api.nvim_list_wins()) do
            if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == "sidekick_terminal" then
                if resize and vim.api.nvim_win_get_config(win).relative == "" then
                    vim.api.nvim_win_set_width(win, M.width())
                end
                vim.wo[win].winbar = ""
            end
        end
    end
    highlights()
    local group = vim.api.nvim_create_augroup("ConfigSidekickUI", { clear = true })
    vim.api.nvim_create_autocmd("ColorScheme", {
        group = group, callback = function() highlights(); vim.schedule(function() refresh(false) end) end,
    })
    vim.api.nvim_create_autocmd({ "WinEnter", "BufWinEnter", "TermOpen" }, {
        group = group,
        callback = function(ev)
            if vim.bo[ev.buf].filetype == "sidekick_terminal" then
                vim.schedule(function() refresh(false) end)
            end
        end,
    })
    vim.api.nvim_create_autocmd("VimResized", {
        group = group, callback = function() vim.schedule(function() refresh(true) end) end,
    })
end

return M
