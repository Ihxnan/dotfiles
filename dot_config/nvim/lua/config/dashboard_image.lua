-- Reuse fish's image collection without moving or deleting its files.
local M = {}
local source, selected, floating, buffer, placement
local render_version = 0
local last_size
local function image_api()
    local ok, image = pcall(require, "snacks.image")
    if not ok or not image.supports_terminal() then return end
    -- Placeholder support lets the image stay inside its own panel.
    if not image.terminal.env().placeholders then return end
    return image
end

function M.available()
    if not image_api() then return false end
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
        vim.api.nvim_win_set_config(floating, vim.tbl_extend("force", rect, { relative = "win", win = win }))
        if placement then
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
    floating = vim.api.nvim_open_win(buffer, false, vim.tbl_extend("force", rect, {
        relative = "win", win = win, style = "minimal", focusable = false,
        noautocmd = true, zindex = 30,
    }))
    vim.wo[floating].winhighlight = "Normal:AlphaImage,NormalFloat:AlphaImage,EndOfBuffer:AlphaImage"
    vim.api.nvim_win_call(floating, function()
        placement = image_api().placement.new(buffer, source, {
            pos = { 1, 0 }, inline = true, width = rect.width, height = rect.height,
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
    vim.api.nvim_create_autocmd({ "VimResized", "WinResized", "BufWinEnter" }, {
        group = group,
        callback = function()
            if pending then return end
            pending = true
            vim.schedule(function()
                pending = false
                for _, win in ipairs(vim.api.nvim_list_wins()) do
                    if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == "alpha" then
                        vim.api.nvim_win_call(win, function() pcall(vim.cmd.AlphaRedraw) end)
                        break
                    end
                end
            end)
        end,
    })
end

return M
