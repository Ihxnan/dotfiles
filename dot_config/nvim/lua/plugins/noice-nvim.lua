local function colors()
    local palette = require("config.editor_ui").colors
    for _, group in ipairs({ "NoiceCmdlinePopup", "NoicePopupmenu" }) do
        vim.api.nvim_set_hl(0, group, { bg = "NONE", fg = palette.text })
    end
    vim.api.nvim_set_hl(0, "NoicePopupmenuSelected", { bg = "#283457", fg = palette.text })
    vim.api.nvim_set_hl(0, "NoicePopupmenuBorder", { bg = "NONE", fg = palette.blue })
    for kind, fg in pairs({
        Cmdline = palette.blue, SearchDown = palette.cyan, SearchUp = palette.purple,
        Lua = palette.blue, Filter = "#ff9e64", Help = palette.gold,
    }) do
        for _, prefix in ipairs({ "Icon", "PopupBorder", "PopupTitle" }) do
            vim.api.nvim_set_hl(0, "NoiceCmdline" .. prefix .. kind, { fg = fg, bg = "NONE" })
        end
    end
end

local function layout(views)
    local width = math.max(1, math.min(80, math.floor(vim.o.columns * 0.8), vim.o.columns - 4))
    local center = math.floor((vim.o.lines - 1) / 2)
    local menu = views.cmdline_popupmenu
    views.cmdline_popup.size.width = width
    views.cmdline_popup.position = { row = center, col = math.floor((vim.o.columns - width) / 2) }
    local search_width = math.min(width, 56, math.floor(vim.o.columns * 0.55))
    views.search_bar.size = { width = search_width }
    views.search_bar.position = { row = math.max(1, vim.o.lines - 3), col = math.floor((vim.o.columns - search_width) / 2) }
    menu.size.width = width
    menu.position.row = center + 3
    menu.size.max_height = math.max(1, math.min(8, vim.o.lines - menu.position.row - 2))
end

local function resize()
    local config = require("noice.config")
    if not config.is_running() then return end
    local views = config.options.views
    layout(views)
    -- Noice caches each command format's view when it builds its routes.
    for view in pairs(require("noice.message.router").get_views()) do
        local opts = view._view_opts
        if opts.view == "cmdline_popup" or opts.view == "cmdline_input" or opts.view == "search_bar" then
            local target = opts.view == "search_bar" and views.search_bar or views.cmdline_popup
            opts.size.width = target.size.width
            opts.position = vim.deepcopy(target.position)
            if view._visible then view:display() end
        end
    end
    local popup = require("noice.ui.popupmenu")
    if popup.state.visible and popup.state.grid == -1 then
        -- Recreate the separate scrollbar at the new menu coordinates.
        popup.backend.on_hide()
        popup.backend.on_show(popup.state)
    end
end

return {
    {
        "folke/noice.nvim",
        event = "VeryLazy",
        dependencies = { "rcarriga/nvim-notify", "MunifTanjim/nui.nvim" },
        opts = {
            lsp = {
                signature = { enabled = true, auto_open = { enabled = false } },
                override = {
                    ["vim.lsp.util.convert_input_to_markdown_lines"] = true,
                    ["vim.lsp.util.stylize_markdown"] = true,
                },
            },
            cmdline = {
                enabled = true,
                view = "cmdline_popup",
                format = {
                    cmdline = { title = " Command " },
                    search_down = { kind = "searchDown", title = " Search ↓ ", view = "search_bar" },
                    search_up = { kind = "searchUp", title = " Search ↑ ", view = "search_bar" },
                    filter = { pattern = "^:%s*!", icon = "$", lang = "bash" },
                    lua = { title = " Lua " },
                    help = { icon = "" },
                },
            },
            popupmenu = { enabled = true, backend = "nui" },
            views = {
                cmdline_popup = {
                    size = { min_width = 1, height = "auto" },
                    win_options = { winhighlight = { NormalFloat = "NoiceCmdlinePopup" } },
                },
                search_bar = { view = "cmdline_popup" },
                cmdline_popupmenu = {
                    relative = "editor",
                    position = { col = "50%" },
                    size = { height = "auto" },
                    win_options = { winhighlight = { NormalFloat = "NoicePopupmenu" } },
                    border = { style = "rounded", padding = { 0, 1 } },
                },
            },
            messages = { enabled = true, view = "notify", view_error = "notify" },
            commands = { history = { view = "split" } },
        },
        config = function(_, opts)
            require("notify").setup({
                background_colour = "#000000",
                minimum_width = 10,
                max_width = function() return math.max(1, math.min(50, math.floor(vim.o.columns * 0.65))) end,
                max_height = 20,
                top_down = false,
            })
            layout(opts.views)
            require("noice").setup(opts)
            colors()
            local group = vim.api.nvim_create_augroup("CommandPalette", { clear = true })
            vim.api.nvim_create_autocmd("ColorScheme", { group = group, callback = colors })
            vim.api.nvim_create_autocmd("VimResized", { group = group, callback = resize })
            vim.opt.wildmode = "longest:full,full"
            vim.opt.wildignorecase = true
        end,
    },
}
