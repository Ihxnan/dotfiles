return {
    {
        "williamboman/mason.nvim",
        lazy = false,
        config = true,
    },

    {
        "WhoIsSethDaniel/mason-tool-installer.nvim",
        lazy = false,
        dependencies = { "williamboman/mason.nvim" },
        opts = {
            ensure_installed = {
                "tree-sitter-cli", -- 原生预编译 CLI，供解析器生成使用
                -- Python
                "black",
                "isort",
                "pyright",

                -- C/C++
                "clang-format",
                "clangd",
                "codelldb",          -- nvim-dap 的 C/C++ 调试适配器

                -- Lua
                "lua-language-server",
                "stylua",

                -- Shell
                "bash-language-server",
                "shellcheck",
                "shfmt",

                -- JS/TS/Web（prettierd 是 prettier 的守护进程版，启动更快）
                "prettierd",
                "typescript-language-server",
                "html-lsp",
                "css-lsp",
                "json-lsp",
                "mmdc",              -- Snacks 的 Mermaid 图片渲染

                -- 构建系统
                "cmakelang",          -- 提供 cmake-format 命令（Mason 包名不同）

                -- 配置文件
                "taplo",             -- TOML 格式化（Rust 实现，速度极快）
            },
            auto_update = false,
            run_on_start = true,
            start_delay = 0,
        },
    },

    {
        "neovim/nvim-lspconfig",
        dependencies = {
            "williamboman/mason.nvim",
            "williamboman/mason-lspconfig.nvim",
        },
        config = function()
            local ok, mason_lsp = pcall(require, "mason-lspconfig")
            if not ok then return end

            mason_lsp.setup({ automatic_enable = false })
            local mason_path = vim.fs.joinpath(vim.fn.stdpath("data"), "mason", "bin")

            local function mason_cmd(name, ...)
                local cmd = { vim.fs.joinpath(mason_path, name) }
                for _, extra in ipairs({ ... }) do
                    cmd[#cmd + 1] = extra
                end
                return cmd
            end

            -- 新版 LSP 配置（Neovim 0.11+）
            local capabilities = vim.lsp.protocol.make_client_capabilities()
            capabilities.textDocument.completion.completionItem.snippetSupport = true

            local on_attach = function(client, bufnr)
                local opts = { buffer = bufnr, noremap = true, silent = true }

                vim.keymap.set("n", "<leader>rn", vim.lsp.buf.rename, vim.tbl_extend("force", opts, { desc = "重命名" }))
                vim.keymap.set("n", "<leader>ca", vim.lsp.buf.code_action, vim.tbl_extend("force", opts, { desc = "代码动作" }))
                -- 引用、实现与类型定义使用内置 grr / gri / grt，避免覆盖 gr 前缀。
                vim.keymap.set("n", "gh", vim.lsp.buf.hover, vim.tbl_extend("force", opts, { desc = "悬浮文档" }))

                -- Markdown 使用这两个快捷键跳转拼写问题。
                if vim.bo[bufnr].filetype ~= "markdown" then
                    vim.keymap.set("n", "<leader>]", function()
                        vim.diagnostic.jump({ count = 1, float = true })
                    end, vim.tbl_extend("force", opts, { desc = "下一个错误" }))

                    vim.keymap.set("n", "<leader>[", function()
                        vim.diagnostic.jump({ count = -1, float = true })
                    end, vim.tbl_extend("force", opts, { desc = "上一个错误" }))
                end

                vim.keymap.set("n", "<leader>dl", vim.diagnostic.setloclist, vim.tbl_extend("force", opts, { desc = "错误列表" }))
                vim.keymap.set("n", "<leader>dh", vim.diagnostic.open_float, vim.tbl_extend("force", opts, { desc = "悬浮错误" }))

                -- ========== Python 专用增强 ==========
                if vim.bo[bufnr].filetype ~= "python" then return end

                if client.name == "pyright" then
                    client.settings = vim.tbl_deep_extend("force", client.settings or client.config.settings or {}, {
                            python = {
                                analysis = {
                                    typeCheckingMode = "basic",
                                    autoSearchPaths = true,
                                    useLibraryCodeForTypes = true,
                                    diagnosticMode = "workspace",
                                    reportMissingImports = "warning",
                                    reportMissingTypeStubs = false,
                                    reportUnusedVariable = "warning",
                                    reportUnusedImport = "warning",
                                    reportGeneralTypeIssues = "warning",
                                },
                                pythonPath = require("config.notebook").python_for_buffer(bufnr, client.root_dir),
                            },
                    })
                    client.config.settings = client.settings
                    client:notify("workspace/didChangeConfiguration", { settings = client.settings })

                end
            end

            -- 服务器配置（新版格式）
            local servers = {
                bashls = {
                    cmd = mason_cmd("bash-language-server", "start"),
                    on_attach = on_attach,
                    capabilities = capabilities,
                    settings = {
                        bashIde = {
                            shellcheckPath = mason_cmd("shellcheck")[1],
                        },
                    },
                },
                lua_ls = {
                    cmd = mason_cmd("lua-language-server"),
                    on_attach = on_attach,
                    capabilities = capabilities,
                    settings = {
                        Lua = {
                            runtime = { version = "LuaJIT" },
                            diagnostics = { globals = { "vim" } },
                            workspace = { checkThirdParty = false },
                        },
                    },
                },
                ts_ls = {
                    cmd = mason_cmd("typescript-language-server", "--stdio"),
                    on_attach = on_attach,
                    capabilities = capabilities,
                },
                html = {
                    cmd = mason_cmd("vscode-html-language-server", "--stdio"),
                    on_attach = on_attach,
                    capabilities = capabilities,
                },
                cssls = {
                    cmd = mason_cmd("vscode-css-language-server", "--stdio"),
                    on_attach = on_attach,
                    capabilities = capabilities,
                },
                jsonls = {
                    cmd = mason_cmd("vscode-json-language-server", "--stdio"),
                    on_attach = on_attach,
                    capabilities = capabilities,
                },
                pyright = {
                    cmd = mason_cmd("pyright-langserver", "--stdio"),
                    before_init = require("config.editor_ui").diagnostic_locale,
                    on_attach = on_attach,
                    capabilities = capabilities,
                },
                clangd = {
                    cmd = mason_cmd("clangd"),
                    on_attach = on_attach,
                    capabilities = capabilities,
                    before_init = require("config.toolchain").clangd_before_init,
                },
            }

            -- ✅ 新版启动方式（无废弃警告）
            require("config.provision").setup_servers(servers)
        end,
    },
}
