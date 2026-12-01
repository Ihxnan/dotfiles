return {
    {
        "benlubas/molten-nvim",
        lazy = false,
        dependencies = { "folke/snacks.nvim" },
        build = function()
            require("config.notebook").install()
            vim.cmd.UpdateRemotePlugins()
        end,
        init = function()
            vim.g.molten_image_provider = "snacks.nvim"
            vim.g.molten_auto_open_output = false
            vim.g.molten_virt_text_output = true
            vim.g.molten_virt_text_max_lines = 12
            vim.g.molten_output_win_max_height = 20
            vim.g.molten_wrap_output = true
        end,
        config = function() require("config.notebook").setup() end,
    },
    {
        "GCBallesteros/jupytext.nvim",
        lazy = false,
        dependencies = { "benlubas/molten-nvim" },
        opts = { style = "percent" },
        config = function(_, opts) require("config.notebook").setup_jupytext(opts) end,
    },
}
