return {
    "brianhuster/live-preview.nvim",
    ft = { "markdown", "html", "asciidoc", "svg" },
    cmd = "LivePreview",
    dependencies = {
        "nvim-telescope/telescope.nvim",
    },
    -- 默认使用系统浏览器；新机器不强制安装 Chromium。
    opts = {},
    config = function(_, opts)
        require("livepreview.config").set(opts)
    end,
}
