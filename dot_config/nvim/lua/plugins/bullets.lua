return {
    "dkarter/bullets.vim",
    ft = "markdown",
    init = function()
        vim.g.bullets_enabled_file_types = { "markdown" }
        vim.g.bullets_set_mappings = 0
        vim.g.bullets_custom_mappings = {
            { "imap", "<CR>", "<Plug>(bullets-newline)" },
            { "inoremap", "<C-j>", "<CR>" },
            { "nmap", "gN", "<Plug>(bullets-renumber)" },
            { "xmap", "gN", "<Plug>(bullets-renumber)" },
            { "nmap", "<leader>x", "<Plug>(bullets-toggle-checkbox)" },
        }
    end,
}
