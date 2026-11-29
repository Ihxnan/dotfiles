return {
    {
        "windwp/nvim-ts-autotag",
        -- 依赖 Tree-sitter，确保先加载
        dependencies = "nvim-treesitter/nvim-treesitter",
        -- 只在特定文件类型下激活（可选，默认全支持）
        ft = {
            "html", "xml", "vue", "javascript", "typescript", "typescriptreact", "javascriptreact", "markdown",
        },
        config = function()
            -- 配置插件
            require("nvim-ts-autotag").setup({
                opts = {
                    enable_rename = true,
                    enable_close = true,
                    enable_close_on_slash = true,
                },
            })
        end,
    },
}
