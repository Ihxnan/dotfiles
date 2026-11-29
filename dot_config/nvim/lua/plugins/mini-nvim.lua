return {
    -- 光标下单词高亮
    {
        "echasnovski/mini.cursorword", -- 高亮当前光标所在单词
        version = false,
        config = function()
            require("mini.cursorword").setup()
        end,
    },
}
