return {
    {
        "goolord/alpha-nvim",
        event = "VimEnter",
        opts = function()
            local theme = require("alpha.themes.dashboard")
            local quote = require("config.dashboard_quote")
            local portrait = require("config.dashboard_image")
            local function geometry(win_width)
                local width = math.max(1, math.min(136, math.floor(win_width * 0.84)))
                local wide = width >= 112
                if not wide then width = math.min(width, 66) end
                local side = wide and math.floor((width - 56) / 2) or 0
                return width, wide, side, wide and 3 or 0
            end
            local focus_ns = vim.api.nvim_create_namespace("AlphaFocus")
            local function focus()
                if vim.bo.filetype ~= "alpha" then return end
                local buf = vim.api.nvim_get_current_buf()
                vim.api.nvim_buf_clear_namespace(buf, focus_ns, 0, -1)
                local row = vim.api.nvim_win_get_cursor(0)[1]
                local line = vim.api.nvim_buf_get_lines(buf, row - 1, row, false)[1] or ""
                if not line:find("⟦", 1, true) then return end
                local win_width = vim.api.nvim_win_get_width(0)
                local width, _, side, gap = geometry(win_width)
                local offset = side + gap
                local middle = width - 2 * offset
                local first = math.floor((win_width - width) / 2) + offset + 1
                local start = math.max(0, vim.fn.virtcol2col(0, row, first) - 1)
                local finish = vim.fn.virtcol2col(0, row, first + middle)
                vim.api.nvim_buf_set_extmark(buf, focus_ns, row - 1, start, {
                    end_col = finish > 0 and finish - 1 or #line,
                    hl_group = "AlphaSelected", priority = 5000,
                })
            end
            local config_dir = vim.fn.stdpath("config")
            local function fit(text, width)
                local out = ""
                for _, char in ipairs(vim.fn.split(text, "\\zs")) do
                    if vim.fn.strdisplaywidth(out .. char) > width then break end
                    out = out .. char
                end
                return out .. string.rep(" ", math.max(0, width - vim.fn.strdisplaywidth(out)))
            end
            local function center(text, width)
                local pad = math.max(0, math.floor((width - vim.fn.strdisplaywidth(text)) / 2))
                return fit(string.rep(" ", pad) .. text, width)
            end
            local function text(value, hl)
                return { type = "text", val = value, opts = { position = "center", hl = hl } }
            end
            local function files(folder)
                return function()
                    require("telescope.builtin").find_files({ search_dirs = { config_dir .. "/" .. folder } })
                end
            end
            local function open(path)
                return function()
                    local target = vim.fn.expand(path)
                    vim.fn.mkdir(vim.fs.dirname(target), "p")
                    vim.cmd.edit(vim.fn.fnameescape(target))
                end
            end
            local entries = {
                { "f", "", "Find file", "<cmd>Telescope find_files<cr>" },
                { "r", "", "Recent files", "<cmd>Telescope oldfiles<cr>" },
                { "n", "", "New file", function()
                    local name = vim.fn.input("File: ", "", "file")
                    if name ~= "" then vim.cmd.edit(vim.fn.fnameescape(vim.fn.expand(name))) end
                end },
                { "tc", "", "C++ / Algorithm arena", open("~/WorkSpace/CPP/test.cpp"), "AlphaCpp" },
                { "tp", "", "Python / Experiment lab", open("~/WorkSpace/Python/test.py"), "AlphaPython" },
                { "td", "", "Markdown / Thought archive", open("~/WorkSpace/MD/tmp.md"), "AlphaMarkdown" },
                { "c", "", "Config", files("lua/config") },
                { "p", "", "Plugins", files("lua/plugins") },
                { "s", "", "Snippets", files("snippets") },
                { "l", "󰒲", "Lazy", "<cmd>Lazy<cr>" },
                { "q", "", "Quit", "<cmd>qa<cr>" },
            }
            local logo = {
                "██╗██╗  ██╗██╗  ██╗███╗   ██╗ █████╗ ███╗   ██╗",
                "██║██║  ██║╚██╗██╔╝████╗  ██║██╔══██╗████╗  ██║",
                "██║███████║ ╚███╔╝ ██╔██╗ ██║███████║██╔██╗ ██║",
                "██║██╔══██║ ██╔██╗ ██║╚██╗██║██╔══██║██║╚██╗██║",
                "██║██║  ██║██╔╝ ██╗██║ ╚████║██║  ██║██║ ╚████║",
                "╚═╝╚═╝  ╚═╝╚═╝  ╚═╝╚═╝  ╚═══╝╚═╝  ╚═╝╚═╝  ╚═══╝",
            }
            local logo_width = 0
            for _, line in ipairs(logo) do logo_width = math.max(logo_width, vim.fn.strdisplaywidth(line)) end
            for i, line in ipairs(logo) do logo[i] = fit(line, logo_width) end
            -- Rebuilt on every Alpha redraw: actual window size, not startup size.
            local function layout()
                local win_width = vim.api.nvim_win_get_width(0)
                local height = vim.api.nvim_win_get_height(0)
                local width, wide, side, gap = geometry(win_width)
                local full_logo = width >= 58 and height >= 32
                local middle = wide and (width - 2 * side - 2 * gap) or width
                local rows = {}
                local function side_spans(value, hl)
                    if not wide then return hl end
                    local spans = type(hl) == "table" and hl or { { hl, 0, -1 } }
                    local function accent(needle, group)
                        local first, last = value:find(needle, 1, true)
                        if first then spans[#spans + 1] = { group, first - 1, last } end
                    end
                    for _, title in ipairs({ "SIGNAL", "RUN CONTROL", "NAVIGATION", "RANDOM PORTRAIT", "CELESTIAL MAP" }) do
                        accent(title, "AlphaPanelTitle")
                    end
                    for _, key in ipairs({ "rc", "rd", "rp", "rn", "rl", "cp", "cd", "rk" }) do
                        accent("  " .. key .. "  ", "AlphaControlKey")
                    end
                    if value:find("RX   ", 1, true) then
                        local healthy = value:find("LISTENING", 1, true)
                        local warning = value:find("ERROR", 1, true) or value:find("PORT IN USE", 1, true)
                        accent(healthy and "LISTENING" or (warning and (value:find("ERROR", 1, true) and "ERROR" or "PORT IN USE") or "STOPPED"),
                            healthy and "AlphaOnline" or (warning and "AlphaWarning" or "AlphaMuted"))
                    end
                    return spans
                end
                local function add(value, hl)
                    if hl == "AlphaSide" or (type(hl) == "table" and hl[1] and hl[1][1] == "AlphaSide") then
                        hl = side_spans(value, hl)
                    end
                    rows[#rows + 1] = text(fit(value, width), hl)
                end
                local function rule(title, hl)
                    local decoration = "── " .. title .. " "
                    add(decoration .. string.rep("─", math.max(0, width - vim.fn.strdisplaywidth(decoration))), hl)
                end
                local sky = {}
                for i = 1, width do
                    sky[i] = i % 29 == 0 and "✦" or (i % 11 == 0 and "·" or " ")
                end
                add(table.concat(sky), "AlphaStars")
                add("╔" .. string.rep("═", math.max(0, width - 2)) .. "╗", "AlphaFrame")
                local function cockpit(content, i)
                    local hl
                    if wide then
                        local port = ({ "✧  PERSONAL ORBIT", "", "NEOVIM", "", "CODE / RUN / REFINE", "✦  IHXNAN" })[i] or ""
                        local starboard = ({ "FLIGHT DECK  ◇", "", os.date("%Y / %m / %d"), "", "It's raining after all!!!", "LOCAL WORKSTATION  ✧" })[i] or ""
                        local inner = width - 2
                        local edge = math.floor((inner - 50) / 2)
                        local before = center(port, edge)
                        local central = center(content, inner - edge * 2)
                        content = before .. central .. center(starboard, edge)
                        local start = #"║" + #before
                        hl = {
                            { "AlphaFrame", 0, -1 },
                            { "AlphaHeaderMeta", #"║", start },
                            { "AlphaLogo" .. i, start, start + #central },
                            { "AlphaHeaderMeta", start + #central, #"║" + #content },
                        }
                    else
                        content = center(content, math.max(0, width - 2))
                    end
                    add("║" .. content .. "║", hl or ("AlphaLogo" .. i))
                end
                if full_logo then
                    for i, row in ipairs(logo) do cockpit(row, i) end
                else
                    cockpit("✦  I H X N A N  ✦", 3)
                end
                add("╚" .. string.rep("═", math.max(0, width - 2)) .. "╝", "AlphaFrame")
                local tagline = quote.get()
                if vim.fn.strdisplaywidth(tagline) > width then
                    tagline = fit(tagline, math.max(0, width - 1)):gsub(" +$", "") .. "…"
                end
                -- Keep the side panels anchored; quote spacing is handled
                -- inside the middle column rather than padding the whole row.
                add("", "AlphaTagline")
                add(center(tagline, width), "AlphaTagline")

                local companion = package.loaded["config.companion"]
                local receiver = "STOPPED"
                if companion then
                    if companion._server then receiver = "LISTENING"
                    elseif companion._last_error then
                        receiver = companion._last_error:find("EADDRINUSE", 1, true) and "PORT IN USE" or "ERROR"
                    end
                end
                local cwd = vim.fn.fnamemodify(vim.fn.getcwd(), ":~")
                if vim.fn.strdisplaywidth(cwd) > math.max(0, side - 8) then cwd = vim.fn.pathshorten(cwd) end
                local left = {
                    "╭─ CELESTIAL MAP", "│", "│      .       ✧", "│   .     _.---._",
                    "│       .'  .    '.", "│  --- /    ◇     \\ ---", "│      \\         /",
                    "│       '.___ _.'", "│   ✦       '       ·", "│", "│   EXPLORE → BUILD",
                    "╰────────────────────", "", "╭─ SIGNAL", "│  DIR  " .. cwd,
                    "│  RX   " .. receiver,
                    "│  PORT " .. (companion and companion.PORT or (tonumber(vim.g.companion_port) or 27121)),
                    "╰────────────────────",
                }
                local show_image = wide and portrait.available()
                if show_image then
                    left[1] = "╭─ RANDOM PORTRAIT"
                    for i = 2, 11 do left[i] = "│" end
                end
                local right = {
                    "╭─ RUN CONTROL", "│", "│  rc  Sample check", "│  rd  Local macro + check",
                    "│  rp  Paste input + run", "│  rn  Reuse input", "│  rl  Interactive run",
                    "│", "│  cp  Save clipboard", "│  cd  Edit input data", "│  rk  GDB debugger",
                    "╰────────────────────────", "", "╭─ NAVIGATION", "│  ↑ ↓     Select entry",
                    "│  Enter   Launch", "│  Key     Direct access", "╰────────────────────────",
                }
                -- Spend extra screen height inside the cockpit, rather than
                -- centering a short dashboard between two large empty areas.
                local extra = math.max(0, height - (#rows + 18 + 3) - 4)
                local gaps, slots = {}, { 1, 2, 4, 5, 7, 8, 9, 10 }
                local middle_extra = math.max(0, extra - 3)
                local item_gap = math.floor(middle_extra / #slots)
                local remainder = middle_extra % #slots
                local group_extra = math.min(1, math.floor(remainder / 2))
                for _, entry in ipairs(slots) do
                    gaps[entry] = item_gap
                end
                local sidebar_slots = { [2] = 1, [3] = 2, [7] = 4, [8] = 5, [12] = 7, [13] = 8, [14] = 9, [15] = 10 }
                local function stretch(panel)
                    local result = {}
                    for i, line in ipairs(panel) do
                        result[#result + 1] = line
                        local count = sidebar_slots[i] and math.floor(extra / #slots) or 0
                        -- Insert space inside a box; between boxes keep it empty.
                        local fill = vim.startswith(line, "│") and "│" or ""
                        for _ = 1, count do result[#result + 1] = fill end
                        if i == 5 or i == 10 then
                            for _ = 1, math.floor((extra % #slots) / 2) do result[#result + 1] = fill end
                        end
                    end
                    return result
                end
                left, right = stretch(left), stretch(right)
                local line_index = 0
                local function panel_row(value)
                    value = value or ""
                    if vim.startswith(value, "╭") then
                        local title = fit(value:sub(#"╭" + 1) .. " ", side - 2)
                        title = title:gsub(" +$", "")
                        return "╭" .. title .. string.rep("─", side - 2 - vim.fn.strdisplaywidth(title)) .. "╮"
                    elseif vim.startswith(value, "╰") then
                        return "╰" .. string.rep("─", side - 2) .. "╯"
                    elseif vim.startswith(value, "│") then
                        return "│" .. fit(value:sub(#"│" + 1), side - 2) .. "│"
                    end
                    return fit(value, side)
                end
                local function left_prefix()
                    return wide and (panel_row(left[line_index]) .. string.rep(" ", gap)) or ""
                end
                local function surround(content)
                    line_index = line_index + 1
                    if not wide then return fit(content, width), 0 end
                    return left_prefix() .. fit(content, middle) .. string.rep(" ", gap)
                        .. panel_row(right[line_index]), side + gap
                end
                for _ = 1, 3 do
                    local blank = surround("")
                    add(blank, "AlphaSide")
                end
                for i, entry in ipairs(entries) do
                    local title = ({ [1] = "◇  LAUNCH PAD", [4] = "⚡ COMPETITIVE CORE", [7] = "⌘  ENGINE ROOM" })[i]
                    if title then
                        if i > 1 then
                            for _ = 1, 1 + group_extra do
                                local blank = surround("")
                                add(blank, "AlphaSide")
                            end
                        end
                        local heading = title .. " " .. string.rep("─", math.max(0, middle - vim.fn.strdisplaywidth(title) - 1))
                        local value = surround(heading)
                        local start = #left_prefix()
                        add(value, {
                            { "AlphaSide", 0, -1 },
                            { ({ [1] = "AlphaSection", [4] = "AlphaCpp", [7] = "AlphaMarkdown" })[i], start, start + #fit(heading, middle) },
                        })
                    end
                    local key, icon, name, action, color = unpack(entry)
                    if middle < 42 then name = name:match("^(.-) / ") or name end
                    local shortcut = "⟦ " .. key .. " ⟧"
                    local label = " ▸ " .. icon .. "  " .. name
                    label = fit(label, math.max(0, middle - vim.fn.strdisplaywidth(shortcut) - 1)) .. " " .. shortcut
                    local value, offset = surround(label)
                    local item = theme.button(key, value, type(action) == "string" and action or nil)
                    item.opts.shortcut = nil
                    item.opts.hl_shortcut = nil -- shortcut is already included in the responsive row
                    item.opts.width = width
                    item.opts.cursor = offset + 1
                    local start = #left_prefix()
                    item.opts.hl = side_spans(value, {
                        { "AlphaSide", 0, -1 },
                        { color or "AlphaButtons", start, start + #fit(label, middle) },
                        { "AlphaShortcut", start + #label - #shortcut, start + #label },
                    })
                    if type(action) == "function" then
                        item.on_press = action
                        item.opts.keymap = { "n", key, action, { noremap = true, silent = true, nowait = true } }
                    end
                    rows[#rows + 1] = item
                    for _ = 1, gaps[i] or 0 do
                        local value = surround("")
                        add(value, "AlphaSide")
                    end
                end
                if wide then
                    while line_index < #left do
                        local value = surround("")
                        add(value, "AlphaSide")
                    end
                end
                rows[#rows + 1] = { type = "padding", val = 1 + remainder % 2 }
                rule("✧  SYSTEM READY", "AlphaFrame")
                local stats = require("lazy").stats()
                local footer = string.format("%d plugins  /  %.1f ms", stats.count, stats.startuptime)
                if wide then footer = "◇  " .. footer .. string.rep(" ", math.max(2, width - #footer - 35)) .. "READY FOR THE NEXT CHALLENGE  ✦" end
                add(wide and footer or center(footer, width), "AlphaFooter")
                local top = math.min(2, math.max(0, math.floor((height - #rows) / 2)))
                table.insert(rows, 1, { type = "padding", val = top })
                local win = vim.api.nvim_get_current_win()
                local rect
                if show_image then
                    local panel_height = 0
                    for i = 2, #left do
                        if vim.startswith(left[i], "╰") then break end
                        panel_height = panel_height + 1
                    end
                    rect = {
                        row = top + (full_logo and 6 or 1) + 6,
                        col = math.floor((win_width - width) / 2) + 2,
                        width = side - 4, height = panel_height,
                    }
                end
                portrait.schedule(win, rect)
                vim.schedule(function()
                    if vim.api.nvim_win_is_valid(win) then vim.api.nvim_win_call(win, focus) end
                end)
                return rows
            end
            return { focus = focus, opts = { layout = { { type = "group", val = layout } }, opts = { margin = 0 } } }
        end,
        config = function(_, dashboard)
            local function highlights()
                local palette = { "#cbb7ff", "#bba9fb", "#a99ef6", "#929ff1", "#81b4ee", "#86d8ed" }
                for i, color in ipairs(palette) do vim.api.nvim_set_hl(0, "AlphaLogo" .. i, { fg = color, bold = true }) end
                local groups = {
                    AlphaFrame = { fg = "#526784" }, AlphaStars = { fg = "#d9bb83" },
                    AlphaSide = { fg = "#8292ad" }, AlphaTagline = { fg = "#d5bf9e", italic = true },
                    AlphaButtons = { fg = "#c8d3eb" }, AlphaShortcut = { fg = "#8ee1df", bold = true },
                    AlphaSection = { fg = "#b4a3e8", bold = true }, AlphaCpp = { fg = "#8dbcf5" },
                    AlphaPython = { fg = "#dfc08d" }, AlphaMarkdown = { fg = "#9bceb3" },
                    AlphaFooter = { fg = "#9caecb" },
                    AlphaImage = { bg = "NONE" },
                    AlphaHeaderMeta = { fg = "#8c9bb7" },
                    AlphaPanelTitle = { fg = "#b3c8e7", bold = true },
                    AlphaControlKey = { fg = "#80c9d3", bold = true },
                    AlphaOnline = { fg = "#9bceb3", bold = true },
                    AlphaWarning = { fg = "#e4ad79", bold = true },
                    AlphaMuted = { fg = "#7e8ba5" },
                    AlphaSelected = { bg = "#293a52", bold = true },
                }
                for name, opts in pairs(groups) do vim.api.nvim_set_hl(0, name, opts) end
            end
            highlights()
            local group = vim.api.nvim_create_augroup("ConfigAlpha", { clear = true })
            vim.api.nvim_create_autocmd({ "CursorMoved", "BufEnter" }, {
                group = group,
                callback = function()
                    local win = vim.api.nvim_get_current_win()
                    if vim.bo.filetype == "alpha" then
                        vim.schedule(function()
                            if vim.api.nvim_win_is_valid(win) then vim.api.nvim_win_call(win, dashboard.focus) end
                        end)
                    end
                end,
            })
            vim.api.nvim_create_autocmd("ColorScheme", { group = group, callback = highlights })
            require("alpha").setup(dashboard.opts)
            require("config.dashboard_image").setup()
            local function dashboard_windows()
                local windows = {}
                for _, win in ipairs(vim.api.nvim_list_wins()) do
                    if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == "alpha" then
                        windows[#windows + 1] = win
                    end
                end
                return windows
            end
            local function redraw_status()
                vim.schedule(function()
                    for _, win in ipairs(dashboard_windows()) do
                        vim.api.nvim_win_call(win, function() pcall(vim.cmd.AlphaRedraw) end)
                    end
                end)
            end
            vim.api.nvim_create_autocmd("DirChanged", { group = group, callback = redraw_status })
            vim.api.nvim_create_autocmd("User", {
                group = group, pattern = "CompanionStateChanged", callback = redraw_status,
            })
            require("config.dashboard_quote").start(function()
                for _, win in ipairs(dashboard_windows()) do
                    vim.api.nvim_win_call(win, function() pcall(vim.cmd.AlphaRedraw) end)
                end
            end, function() return #dashboard_windows() > 0 end)
            vim.api.nvim_create_autocmd("User", {
                group = group, pattern = "LazyVimStarted", once = true,
                callback = function() pcall(vim.cmd.AlphaRedraw) end,
            })
        end,
    },
}
