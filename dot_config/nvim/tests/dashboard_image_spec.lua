-- Run: nvim --headless --clean -n -i NONE -l tests/dashboard_image_spec.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
local folder = vim.fn.tempname()
vim.fn.mkdir(folder .. "/used", "p")
vim.fn.writefile({}, folder .. "/a.jpg")
vim.fn.writefile({}, folder .. "/used/b.png")
vim.g.dashboard_image_dir = folder
local supported, created, closed, updated, sent = true, 0, 0, 0, 0
local cached_image = {
    sent = true,
    ready = function() return true end,
    send = function(self) sent = sent + 1; self.sent = true end,
}
package.loaded["snacks.image"] = {
    supports_terminal = function() return supported end,
    terminal = { env = function() return { placeholders = true } end },
    placement = { new = function(buf, path, opts)
        assert(vim.api.nvim_buf_is_valid(buf))
        assert(path == folder .. "/a.jpg" or path == folder .. "/used/b.png")
        created = created + 1
        return { img = cached_image, opts = opts, close = function() closed = closed + 1 end,
            show = function() end,
            update = function() updated = updated + 1 end }
    end },
}
local function tests()
    local image = require("config.dashboard_image")
    assert(image.available())
    local win = vim.api.nvim_get_current_win()
    vim.bo.filetype = "alpha"
    image.setup()
    image.render(win, { row = 2, col = 2, width = 20, height = 10 })
    assert(created == 1 and vim.api.nvim_get_current_win() == win)
    assert(sent == 1, "Cached image data must be resent on opening")
    image.render(win, { row = 2, col = 2, width = 25, height = 12 })
    assert(created == 1 and updated == 2 and sent == 2)
    image.render(win, nil)
    assert(closed == 1 and #vim.api.nvim_list_wins() == 1)
    -- Coalesced narrow/wide layouts must leave the newest image visible.
    image.schedule(win, { row = 2, col = 2, width = 20, height = 10 })
    image.schedule(win, nil)
    image.schedule(win, { row = 2, col = 2, width = 25, height = 12 })
    assert(vim.wait(100, function() return created == 2 end))
    assert(sent == 3, "Restoring a wide layout must resend cached image data")
    image.render(win, { row = 2, col = 2, width = 20, height = 10 })
    vim.api.nvim_set_current_buf(vim.api.nvim_create_buf(true, false))
    assert(closed == 2 and #vim.api.nvim_list_wins() == 1)
    supported = false
    assert(not image.available())
    print("PASS: cached images, float resizing, focus, narrow layout and exit cleanup")
end
local ok, err = xpcall(tests, debug.traceback)
require("config.dashboard_image").close()
vim.fn.delete(folder, "rf")
if not ok then io.stderr:write(err .. "\n"); vim.cmd("cquit 1") end
vim.cmd("qa!")
