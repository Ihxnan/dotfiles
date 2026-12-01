return {
    "lukas-reineke/indent-blankline.nvim",
    main = "ibl",
    event = "UIEnter",
    opts = {
        indent = {
            char = "│",
            highlight = { "EditorIndent1", "EditorIndent2", "EditorIndent3",
                "EditorIndent4", "EditorIndent5", "EditorIndent6" },
        },
        whitespace = { remove_blankline_trail = false },
        -- Same glyph for both layers avoids a sideways jump when scope changes.
        scope = {
            enabled = true, char = "│", highlight = "EditorScope",
            show_start = false, show_end = false,
        },
    },
    config = function(_, opts)
        local hooks = require("ibl.hooks")
        -- IBL reapplies these on colorscheme changes before rendering guides.
        hooks.register(hooks.type.HIGHLIGHT_SETUP, function()
            local colors = { "#bb9af7", "#7dcfff", "#9ece6a", "#e0af68", "#ff9e64", "#f7768e" }
            for i, color in ipairs(colors) do
                vim.api.nvim_set_hl(0, "EditorIndent" .. i, { fg = color, nocombine = true })
            end
            vim.api.nvim_set_hl(0, "EditorScope", { fg = "#7aa2f7", nocombine = true })
        end)
        require("ibl").setup(opts)
    end,
}
