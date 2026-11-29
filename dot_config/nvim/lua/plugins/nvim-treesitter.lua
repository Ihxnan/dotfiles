return {
    "nvim-treesitter/nvim-treesitter",
    -- 解析器由 provision 在 CLI 就绪后安装；更新 queries 时同步已有解析器。
    build = function()
        if vim.fn.executable("tree-sitter") == 1 then
            require("nvim-treesitter").update(nil, { max_jobs = 2 }):wait(300000)
        end
    end,
    lazy = false,
    dependencies = { "WhoIsSethDaniel/mason-tool-installer.nvim" },
    config = function()
        require("config.provision").setup_treesitter()
    end,
}
