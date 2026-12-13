-- Real Snacks placement, with terminal transport mocked (no graphical UI needed).
-- nvim --headless --clean -n -i NONE -l tests/dashboard_image_integration_spec.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
vim.opt.rtp:prepend(vim.fn.stdpath("data") .. "/lazy/snacks.nvim")
local folder = assert(vim.uv.fs_mkdtemp("/tmp/dashboard-image-real-XXXXXX"))
local image = require("snacks").image
image.config.cache = folder .. "/cache"
image.terminal.detect = function(callback) callback({}) end
image.terminal.env = function() return { supported = true, placeholders = true, remote = false } end
image.terminal.request = function() end
image.terminal.size = function() return { cell_width = 9, cell_height = 18, scale = 1 } end
image.image.convert = function() return folder .. "/portrait.png" end
local dashboard = require("config.dashboard_image")
local function tests()
    -- Editor popups use rounded borders; the dashboard image must not inherit one.
    require("config.editor_ui").setup()
    assert(vim.system({ "magick", "-size", "240x400", "xc:skyblue", folder .. "/portrait.png" }):wait().code == 0)
    vim.g.dashboard_image_dir = folder
    local parent = vim.api.nvim_get_current_win()
    vim.bo.filetype = "alpha"
    dashboard.available()
    assert(vim.wait(100, dashboard.available))
    dashboard.setup()
    for _, dimensions in ipairs({ { 40, 18 }, { 10, 20 }, { 50, 16 } }) do
        local width, height = unpack(dimensions)
        dashboard.render(parent, { row = 1, col = 1, width = width, height = height })
        local fitted = image.util.fit(folder .. "/portrait.png", { width = width, height = height })
        local row = math.floor((height - fitted.height) / 2)
        local col = math.floor((width - fitted.width) / 2)
        assert(vim.wait(500, function()
            for _, win in ipairs(vim.api.nvim_list_wins()) do
                if win ~= parent then
                    local border = vim.api.nvim_win_get_config(win).border
                    assert(not border or border == "none" or #border == 0, "Dashboard image inherited the global float border")
                    local marks = vim.api.nvim_buf_get_extmarks(vim.api.nvim_win_get_buf(win), image.placement.ns, 0, -1, { details = true })
                    if #marks == fitted.height then
                        for i, mark in ipairs(marks) do
                            -- Every image row must overlay a visible buffer row.
                            if mark[2] ~= row + i - 1 or not mark[4].virt_text
                                or mark[4].virt_text_win_col ~= col or mark[4].virt_lines then return false end
                        end
                        return true
                    end
                end
            end
            return false
        end), "Image grid is missing, off-screen or not centered")
    end
    vim.api.nvim_create_user_command("AlphaRedraw", function()
        dashboard.schedule(parent, { row = 1, col = 1, width = 50, height = 16 })
    end, {})
    local popup = vim.api.nvim_open_win(vim.api.nvim_create_buf(false, true), true, {
        relative = "editor", row = 1, col = 1, width = 20, height = 5, style = "minimal",
    })
    assert(#vim.api.nvim_list_wins() == 2, "Picker must hide the old image float")
    vim.api.nvim_win_close(popup, true)
    assert(vim.wait(500, function()
        for _, win in ipairs(vim.api.nvim_list_wins()) do
            if win ~= parent then
                local marks = vim.api.nvim_buf_get_extmarks(vim.api.nvim_win_get_buf(win), image.placement.ns, 0, -1, {})
                if #marks > 0 then return true end
            end
        end
        return false
    end), "Real Snacks placement did not return after closing picker")
    dashboard.render(parent, nil)
    assert(#vim.api.nvim_list_wins() == 1)
    print("PASS: real Snacks grid stays centered across resizing and returns after closing picker")
end
local ok, err = xpcall(tests, debug.traceback)
dashboard.close()
vim.fn.delete(folder, "rf")
if not ok then io.stderr:write(err .. "\n"); vim.cmd("cquit 1") end
vim.cmd("qa!")
