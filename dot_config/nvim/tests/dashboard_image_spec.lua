-- Run: nvim --headless --clean -n -i NONE -l tests/dashboard_image_spec.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
local folder = vim.fn.tempname()
vim.fn.mkdir(folder .. "/used", "p")
vim.fn.writefile({}, folder .. "/a.jpg")
vim.fn.writefile({}, folder .. "/used/b.png")
vim.g.dashboard_image_dir = folder
local supported, created, closed, updated, sent = true, 0, 0, 0, 0
local detection_done
local conversion_done, conversions, prepared_source
conversions = 0
local cached_image = {
    file = "test.png",
    sent = true,
    ready = function() return true end,
    send = function(self) sent = sent + 1; self.sent = true end,
}
package.loaded["snacks.image"] = {
    convert = { convert = function(opts)
        prepared_source = opts.src
        conversion_done = opts.on_done
        return { run = function() conversions = conversions + 1 end }
    end },
    util = { fit = function() return { width = 8, height = 6 } end },
    supports_terminal = function() return supported end,
    terminal = {
        detect = function(callback) detection_done = callback end,
        env = function() return { placeholders = true } end,
    },
    placement = { new = function(buf, path, opts)
        assert(vim.api.nvim_buf_is_valid(buf))
        assert(path == folder .. "/a.jpg" or path == folder .. "/used/b.png")
        created = created + 1
        return { img = cached_image, opts = opts, close = function() closed = closed + 1 end,
            show = function() end,
            update = function(self)
                updated = updated + 1
                if opts.on_update_pre then opts.on_update_pre(self) end
                assert(opts.pos[1] == 1 + math.floor((opts.height - 6) / 2))
                assert(opts.pos[2] == math.floor((opts.width - 8) / 2))
                assert(vim.api.nvim_buf_line_count(buf) >= opts.range[3])
                if opts.on_update then opts.on_update(self) end
            end }
    end },
}
local function tests()
    local image = require("config.dashboard_image")
    assert(not image.available(), "Wait for asynchronous terminal detection")
    assert(detection_done)
    assert(conversions == 1, "Conversion must start before terminal detection completes")
    image.prepare()
    assert(conversions == 1, "Prewarming must not start duplicate conversion jobs")
    detection_done()
    vim.wait(20)
    assert(not image.available(), "Do not race placement against unfinished conversion")
    conversion_done()
    assert(image.available())
    local win = vim.api.nvim_get_current_win()
    vim.bo.filetype = "alpha"
    image.setup()
    image.render(win, { row = 2, col = 2, width = 20, height = 10 })
    assert(created == 1 and vim.api.nvim_get_current_win() == win)
    assert(prepared_source == folder .. "/a.jpg" or prepared_source == folder .. "/used/b.png")
    assert(sent == 1, "Cached image data must be resent on opening")
    assert(vim.wait(300, function() return sent == 2 end), "Repaint after initial conversion/render")
    image.render(win, { row = 2, col = 2, width = 25, height = 12 })
    assert(created == 1 and updated == 3 and sent == 3)
    image.render(win, nil)
    assert(closed == 1 and #vim.api.nvim_list_wins() == 1)
    -- Coalesced narrow/wide layouts must leave the newest image visible.
    image.schedule(win, { row = 2, col = 2, width = 20, height = 10 })
    image.schedule(win, nil)
    image.schedule(win, { row = 2, col = 2, width = 25, height = 12 })
    assert(vim.wait(100, function() return created == 2 end))
    assert(sent == 4, "Restoring a wide layout must resend cached image data")
    -- A picker leaves Alpha displayed; returning does not fire BufWinEnter.
    local redraws = 0
    vim.api.nvim_create_user_command("AlphaRedraw", function()
        redraws = redraws + 1
        image.schedule(win, { row = 2, col = 2, width = 25, height = 12 })
    end, {})
    local popup = vim.api.nvim_open_win(vim.api.nvim_create_buf(false, true), true, {
        relative = "editor", row = 1, col = 1, width = 20, height = 5, style = "minimal",
    })
    assert(closed == 2, "Opening a picker should hide the image")
    vim.api.nvim_win_close(popup, true)
    assert(vim.wait(300, function() return created == 3 end), "Image must return after closing a picker")
    assert(redraws > 0 and sent >= 5, "Returning to Alpha must redraw and resend cached pixels")
    image.render(win, { row = 2, col = 2, width = 20, height = 10 })
    vim.api.nvim_set_current_buf(vim.api.nvim_create_buf(true, false))
    assert(closed == 3 and #vim.api.nvim_list_wins() == 1)
    supported = false
    assert(not image.available())
    print("PASS: cached images, float resizing, focus, narrow layout and exit cleanup")
end
local ok, err = xpcall(tests, debug.traceback)
require("config.dashboard_image").close()
vim.fn.delete(folder, "rf")
if not ok then io.stderr:write(err .. "\n"); vim.cmd("cquit 1") end
vim.cmd("qa!")
