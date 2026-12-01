local M = {}
M.colors = {
    base = "#1a1b26", panel = "#24283b", raised = "#292e42", text = "#c0caf5",
    muted = "#565f89", cyan = "#7dcfff", blue = "#7aa2f7", purple = "#bb9af7",
    green = "#9ece6a", gold = "#e0af68", red = "#f7768e",
}
local function mode_color()
    local mode = vim.api.nvim_get_mode().mode:sub(1, 1)
    local c = M.colors
    if mode == "i" then return c.green end
    if mode == "v" or mode == "V" or mode == "\22" then return c.purple end
    if mode == "R" then return c.red end
    if mode == "c" then return c.gold end
    return c.cyan
end

function M.diagnostic_summary(diagnostic)
    local message = diagnostic.message:gsub("%s+", " ")
    local result = ""
    for _, char in ipairs(vim.fn.split(message, "\\zs")) do
        if vim.fn.strdisplaywidth(result .. char) > 65 then return result .. "…" end
        result = result .. char
    end
    return result
end

function M.toggle_inlay()
    local buf = vim.api.nvim_get_current_buf()
    local clients = vim.lsp.get_clients({ bufnr = buf, method = "textDocument/inlayHint" })
    if #clients == 0 then
        vim.notify("当前语言服务器不支持参数/类型提示", vim.log.levels.INFO)
        return
    end
    local filter = { bufnr = buf }
    vim.lsp.inlay_hint.enable(not vim.lsp.inlay_hint.is_enabled(filter), filter)
end

function M.diagnostic_locale(params)
    -- Locale is negotiated during initialization, not via settings updates.
    if vim.g.diagnostic_language then params.locale = vim.g.diagnostic_language end
end

function M.select_diagnostic_language()
    vim.ui.select({
        { label = "简体中文（Pyright）", locale = "zh-cn" },
        { label = "English (Pyright)", locale = "en" },
    }, {
        prompt = "诊断语言（其他语言服务器可能不支持）",
        format_item = function(item) return item.label end,
    }, function(choice)
        if not choice or vim.g.diagnostic_language == choice.locale then return end
        vim.g.diagnostic_language = choice.locale
        local clients = vim.lsp.get_clients({ name = "pyright" })
        if #clients == 0 then
            vim.notify("已选择 " .. choice.label .. "，下次 Pyright 启动时生效")
            return
        end
        vim.lsp.enable("pyright", false)
        vim.defer_fn(function() vim.lsp.enable("pyright", true) end, 200)
        vim.notify("Pyright 正在重启并切换至 " .. choice.label .. "；clangd 等服务器不受影响")
    end)
end

function M.mode_highlights()
    local c, accent = M.colors, mode_color()
    for name, value in pairs({
        CursorLineNr = { fg = accent, bold = true },
        FloatTitle = { fg = accent, bg = c.panel, bold = true },
        FloatBorder = { fg = accent, bg = c.panel },
    }) do vim.api.nvim_set_hl(0, name, value) end
end

function M.highlights()
    local c = M.colors
    for name, value in pairs({
        CursorLine = { bg = "#22273a" }, LineNr = { fg = "#485579" },
        LineNrAbove = { fg = "#566184" }, LineNrBelow = { fg = "#485579" },
        FoldColumn = { fg = c.muted, bg = "NONE" }, SignColumn = { bg = "NONE" },
        WinBar = { fg = c.text, bg = "NONE" }, WinBarNC = { fg = c.muted, bg = "NONE" },
        EditorScope = { fg = c.blue, nocombine = true },
        BlinkCmpMenu = { fg = c.text, bg = c.panel },
        BlinkCmpMenuBorder = { fg = c.blue, bg = c.panel },
        BlinkCmpMenuSelection = { fg = c.text, bg = c.raised, bold = true },
        BlinkCmpLabel = { fg = c.text }, BlinkCmpLabelMatch = { fg = c.cyan, bold = true },
        BlinkCmpLabelDescription = { fg = c.muted }, BlinkCmpSource = { fg = c.muted },
        BlinkCmpKind = { fg = c.purple },
        BlinkCmpDoc = { fg = c.text, bg = c.panel },
        BlinkCmpDocBorder = { fg = c.purple, bg = c.panel },
        BlinkCmpDocSeparator = { fg = c.muted, bg = c.panel },
        BlinkCmpSignature = { fg = c.text, bg = c.panel },
        BlinkCmpSignatureBorder = { fg = c.cyan, bg = c.panel },
        BlinkCmpSignatureHelpActiveParameter = { fg = c.gold, bold = true, underline = true },
        NormalFloat = { fg = c.text, bg = c.panel },
        Visual = { bg = "#36415e" }, MatchParen = { fg = c.gold, bg = c.raised, bold = true },
        Folded = { fg = c.purple, bg = c.panel, italic = true },
        NormalNC = { fg = "#929bb8", bg = "NONE" },
        LspInlayHint = { fg = "#6b7394", bg = "NONE", italic = true },
        TreesitterContext = { bg = c.panel },
        TreesitterContextLineNumber = { fg = c.blue, bg = c.panel },
        TreesitterContextBottom = { sp = "#3b4261", underline = true },
        TelescopeNormal = { fg = c.text, bg = c.base },
        TelescopeBorder = { fg = "#3b4261", bg = c.base },
        TelescopePromptNormal = { fg = c.text, bg = c.panel },
        TelescopePromptBorder = { fg = c.blue, bg = c.panel },
        TelescopePromptTitle = { fg = c.base, bg = c.blue, bold = true },
        TelescopePromptPrefix = { fg = c.cyan, bg = c.panel },
        TelescopeResultsTitle = { fg = c.purple, bg = c.base, bold = true },
        TelescopePreviewTitle = { fg = c.green, bg = c.base, bold = true },
        TelescopeSelection = { fg = c.text, bg = c.raised, bold = true },
        TelescopeSelectionCaret = { fg = c.cyan, bg = c.raised },
        TelescopeMatching = { fg = c.gold, bold = true },
        NeoTreeNormal = { bg = "NONE" }, NeoTreeNormalNC = { bg = "NONE" },
        NeoTreeDirectoryName = { fg = c.blue }, NeoTreeDirectoryIcon = { fg = c.blue },
        NeoTreeRootName = { fg = c.purple, bold = true },
        NeoTreeIndentMarker = { fg = "#343c55" },
        NeoTreeExpander = { fg = c.muted },
        NeoTreeCursorLine = { bg = c.panel, bold = true },
        WhichKey = { fg = c.cyan, bold = true }, WhichKeyGroup = { fg = c.purple },
        WhichKeyDesc = { fg = c.text }, WhichKeySeparator = { fg = c.muted },
        WhichKeyNormal = { fg = c.text, bg = c.panel },
        WhichKeyBorder = { fg = c.blue, bg = c.panel },
        Search = { fg = c.text, bg = "#3e4568" },
        CurSearch = { fg = c.base, bg = c.gold, bold = true },
        IncSearch = { fg = c.base, bg = c.cyan, bold = true },
        Whitespace = { fg = "#343c55" }, NonText = { fg = "#343c55" },
        GitSignsAdd = { fg = c.green, bg = "NONE" },
        GitSignsChange = { fg = c.blue, bg = "NONE" },
        GitSignsDelete = { fg = c.red, bg = "NONE" },
    }) do vim.api.nvim_set_hl(0, name, value) end
    M.mode_highlights()
end

function M.setup()
    vim.opt.winborder = "rounded"
    -- Minimum width includes the gap after the number. Neovim expands it for
    -- large files; signs retain a dedicated column for diagnostics/debugging.
    vim.opt.numberwidth = 2
    vim.opt.signcolumn = "yes:1"
    vim.opt.foldcolumn = "0"
    vim.opt.fillchars:append({ eob = " ", foldopen = "▾", foldclose = "▸", foldsep = " ", vert = "│" })
    vim.diagnostic.config({
        severity_sort = true,
        update_in_insert = false,
        underline = true,
        virtual_lines = false,
        virtual_text = { spacing = 2, prefix = "●", format = M.diagnostic_summary },
        float = { border = "rounded", source = "if_many" },
    })
    vim.keymap.set("n", "<leader>uh", M.toggle_inlay, { desc = "切换参数 / 类型提示" })
    vim.keymap.set("n", "<leader>ul", M.select_diagnostic_language, { desc = "选择诊断语言（Pyright）" })
    M.highlights()
    local group = vim.api.nvim_create_augroup("ConfigEditorUI", { clear = true })
    vim.api.nvim_create_autocmd("LspAttach", {
        group = group,
        callback = function(ev)
            local client = vim.lsp.get_client_by_id(ev.data.client_id)
            if client and client:supports_method("textDocument/inlayHint", ev.buf) then
                vim.lsp.inlay_hint.enable(true, { bufnr = ev.buf })
            end
        end,
    })
    vim.api.nvim_create_autocmd("ColorScheme", { group = group, callback = M.highlights })
    vim.api.nvim_create_autocmd("ModeChanged", {
        group = group, callback = function() M.mode_highlights(); vim.cmd.redrawstatus() end,
    })
    local function refresh()
        if vim.api.nvim_win_get_config(0).relative ~= "" then return end
        local editing = vim.bo.buftype == "" and vim.bo.filetype ~= "alpha" and vim.api.nvim_buf_get_name(0) ~= ""
        vim.wo.winbar = ""
        vim.wo.cursorline = editing
    end
    vim.api.nvim_create_autocmd({ "BufWinEnter", "WinEnter", "BufFilePost", "FileType" }, { group = group, callback = refresh })
    vim.api.nvim_create_autocmd("WinLeave", {
        group = group, callback = function()
            if vim.api.nvim_win_get_config(0).relative == "" then vim.wo.cursorline = false end
        end,
    })
    refresh()
end

return M
