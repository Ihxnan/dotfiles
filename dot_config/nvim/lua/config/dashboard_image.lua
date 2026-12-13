-- Reuse fish's image collection without moving or deleting its files.
local M = {}
local source, selected, floating, buffer, placement
local render_version = 0
local last_size
local detecting, terminal_ready = false, false
local preparing, prepared = false, false
local function redraw()
    for _, win in ipairs(vim.api.nvim_list_wins()) do
        if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == "alpha" then
            vim.api.nvim_win_call(win, function() pcall(vim.cmd.AlphaRedraw) end)
            break
        end
    end
end
local function image_api()
    local ok, image = pcall(require, "snacks.image")
    if not ok then return end
    -- Terminal identification is asynchronous at startup. Do not cache a
    -- negative capability result or enter a nested vim.wait during Alpha draw.
    if not terminal_ready then
        if not detecting then
            detecting = true
            image.terminal.detect(function()
                vim.schedule(function()
                    terminal_ready = true
                    redraw()
                end)
            end)
        end
        return
    end
    if not image.supports_terminal() then return end
    -- Placeholder support lets the image stay inside its own panel.
    if not image.terminal.env().placeholders then return end
    return image
end

local function select_source()
    if not selected then
        selected = true
        local folder = vim.g.dashboard_image_dir or (vim.fn.expand("~") .. "/.cache/fastfetch_waifu")
        local candidates = {}
        for _, dir in ipairs({ folder, folder .. "/used" }) do
            local scan = vim.uv.fs_scandir(dir)
            if scan then
                while true do
                    local name, kind = vim.uv.fs_scandir_next(scan)
                    if not name then break end
                    if kind == "file" and name:lower():match("%.%w+$") then
                        local ext = name:match("%.([^.]*)$"):lower()
                        if vim.tbl_contains({ "jpg", "jpeg", "png", "webp" }, ext) then
                            candidates[#candidates + 1] = dir .. "/" .. name
                        end
                    end
                end
            end
        end
        if #candidates > 0 then
            source = candidates[(vim.uv.hrtime() % #candidates) + 1]
        end
    end
    return source ~= nil
end

-- Start conversion while terminal detection and Alpha initialization proceed.
-- Use the converter directly: creating a Snacks Image would send pixels before
-- terminal detection has completed. Placement later reuses the conversion cache.
function M.prepare()
    if not select_source() then return end
    image_api()
    if preparing then return end
    local ok, image = pcall(require, "snacks.image")
    if not ok then return end
    preparing = true
    local started = pcall(function()
        image.convert.convert({
            src = source,
            on_done = function()
                prepared = true
                vim.schedule(redraw)
            end,
        }):run()
    end)
    -- Preserve normal rendering if prewarming is unavailable.
    if not started then prepared = true end
end

function M.available()
    M.prepare()
    return image_api() ~= nil and source ~= nil and prepared
end

function M.close()
    if placement then pcall(function() placement:close() end); placement = nil end
    if floating and vim.api.nvim_win_is_valid(floating) then vim.api.nvim_win_close(floating, true) end
    floating = nil
    if buffer and vim.api.nvim_buf_is_valid(buffer) then vim.api.nvim_buf_delete(buffer, { force = true }) end
    buffer = nil
    last_size = nil
end

local function refresh(resend)
    if not placement then return end
    -- A terminal resize may discard graphics while Snacks still caches `sent`
    -- and an unchanged placement state. Restore both the pixels and the grid.
    if resend and placement.img and placement.img:ready() and placement.img.sent then
        placement.img.sent = false
        placement.img:send()
    end
    placement._state = nil
    placement:show()
    placement:update()
end

local function center_image(current)
    local size = image_api().util.fit(current.img.file, {
        width = current.opts.width, height = current.opts.height,
    }, { info = current.img.info })
    current.opts.pos = {
        1 + math.max(0, math.floor((current.opts.height - size.height) / 2)),
        math.max(0, math.floor((current.opts.width - size.width) / 2)),
    }
    -- Reserve real rows so the vertical offset remains a valid placement and
    -- does not depend on scrollable virtual lines at the end of the buffer.
    current.opts.range = {
        current.opts.pos[1], current.opts.pos[2],
        current.opts.pos[1] + size.height - 1, current.opts.pos[2],
    }
end

local function reserve_rows(height)
    local count = vim.api.nvim_buf_line_count(buffer)
    if count >= height then return end
    local lines = {}
    for _ = count + 1, height do lines[#lines + 1] = "" end
    vim.api.nvim_buf_set_lines(buffer, count, count, false, lines)
end

-- Alpha and floating windows can generate multiple resize events in one turn.
-- Apply only the final layout, after the editor has settled its window sizes.
function M.schedule(win, rect)
    render_version = render_version + 1
    local version = render_version
    vim.schedule(function()
        if version == render_version then M.render(win, rect) end
    end)
end

function M.render(win, rect)
    if not rect or not vim.api.nvim_win_is_valid(win)
        or vim.bo[vim.api.nvim_win_get_buf(win)].filetype ~= "alpha" or not M.available() then
        M.close()
        return
    end
    if floating and vim.api.nvim_win_is_valid(floating) then
        vim.api.nvim_win_set_config(floating, vim.tbl_extend("force", rect, { relative = "win", win = win, border = "none" }))
        if placement then
            reserve_rows(rect.height)
            placement.opts.width, placement.opts.height = rect.width, rect.height
            local resized = not last_size or last_size[1] ~= rect.width or last_size[2] ~= rect.height
            last_size = { rect.width, rect.height }
            vim.api.nvim_win_call(floating, function()
                refresh(resized)
            end)
        end
        return
    end
    buffer = vim.api.nvim_create_buf(false, true)
    vim.bo[buffer].bufhidden = "wipe"
    reserve_rows(rect.height)
    floating = vim.api.nvim_open_win(buffer, false, vim.tbl_extend("force", rect, {
        relative = "win", win = win, style = "minimal", focusable = false,
        noautocmd = true, zindex = 30, border = "none",
    }))
    vim.wo[floating].winhighlight = "Normal:AlphaImage,NormalFloat:AlphaImage,EndOfBuffer:AlphaImage"
    vim.api.nvim_win_call(floating, function()
        local first_render = true
        placement = image_api().placement.new(buffer, source, {
            pos = { 1, 0 }, inline = true, conceal = true, width = rect.width, height = rect.height,
            on_update_pre = center_image,
            on_update = function(current)
                if not first_render then return end
                first_render = false
                -- Conversion may finish during the startup screen redraw.
                -- Repaint once after that first successful placement settles.
                vim.defer_fn(function()
                    if placement == current and floating and vim.api.nvim_win_is_valid(floating) then
                        vim.api.nvim_win_call(floating, function() refresh(true) end)
                    end
                end, 100)
            end,
        })
        last_size = { rect.width, rect.height }
        refresh(true)
    end)
end

function M.setup()
    local group = vim.api.nvim_create_augroup("DashboardImage", { clear = true })
    vim.api.nvim_create_autocmd({ "BufLeave", "BufWinLeave" }, {
        group = group,
        callback = function(ev)
            if vim.bo[ev.buf].filetype == "alpha" then M.close() end
        end,
    })
    vim.api.nvim_create_autocmd("VimLeavePre", { group = group, callback = M.close })
    local pending = false
    vim.api.nvim_create_autocmd("User", {
        group = group, pattern = "AlphaReady",
        callback = function() vim.schedule(redraw) end,
    })
    vim.api.nvim_create_autocmd({ "VimResized", "WinResized", "BufWinEnter", "BufEnter", "WinEnter" }, {
        group = group,
        callback = function(ev)
            -- Telescope temporarily takes focus without replacing Alpha's
            -- buffer. Returning fires BufEnter/WinEnter, not BufWinEnter.
            if (ev.event == "BufEnter" or ev.event == "WinEnter")
                and vim.bo[ev.buf].filetype ~= "alpha" then return end
            if pending then return end
            pending = true
            vim.schedule(function()
                pending = false
                redraw()
            end)
        end,
    })
end

return M
