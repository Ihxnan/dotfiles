local M = {}

M.parsers = {
    "c", "cpp", "lua", "vim", "vimdoc", "query", "python", "bash", "html", "xml", "vue",
    "css", "scss", "javascript", "typescript", "tsx", "json", "toml", "cmake",
    "markdown", "markdown_inline", "latex", "yaml", "regex",
}

local function notify(message, level)
    vim.notify("自动安装: " .. message, level or vim.log.levels.INFO)
end

function M.highlight(buf)
    if not vim.api.nvim_buf_is_loaded(buf) or vim.bo[buf].buftype ~= "" then
        return
    end
    local lang = vim.treesitter.language.get_lang(vim.bo[buf].filetype)
    if lang and vim.list_contains(M.parsers, lang) then
        pcall(vim.treesitter.start, buf, lang)
    end
end

function M.install_parsers()
    if M.installing then
        return
    end
    local ts = require("nvim-treesitter")
    local installed = ts.get_installed("parsers")
    local missing = vim.tbl_filter(function(lang)
        return not vim.list_contains(installed, lang)
    end, M.parsers)
    if #missing == 0 then
        return
    end
    -- Mason 下载原生 CLI；不使用 npm 的 tree-sitter-cli 安装脚本。
    if vim.fn.executable("tree-sitter") == 0 then
        return -- MasonToolsUpdateCompleted 后自动重试。
    end
    local required = {}
    for _, command in ipairs({ "curl", "tar" }) do
        if vim.fn.executable(command) == 0 then
            required[#required + 1] = command
        end
    end
    if vim.fn.executable("cc") == 0 and vim.fn.executable("gcc") == 0 and vim.fn.executable("clang") == 0 then
        required[#required + 1] = "C 编译器（cc/gcc/clang）"
    end
    if #required > 0 then
        notify("缺少系统依赖：" .. table.concat(required, ", ") .. "。安装后下次启动会自动重试。", vim.log.levels.WARN)
        return
    end
    M.installing = true
    M.attempts = (M.attempts or 0) + 1
    notify("正在安装 " .. #missing .. " 个 Tree-sitter 解析器…")
    local ok, task = pcall(ts.install, missing, { max_jobs = 2, summary = true })
    if not ok then
        M.installing = false
        notify(tostring(task), vim.log.levels.ERROR)
        return
    end
    task:await(vim.schedule_wrap(function(err, success)
        M.installing = false
        if err or not success then
            if M.attempts < 3 then
                notify("部分解析器未安装完成，稍后自动重试…", vim.log.levels.WARN)
                vim.defer_fn(M.install_parsers, 2000)
            else
                notify("解析器安装未完成；下次启动自动重试。详情见 :messages 和 :checkhealth nvim-treesitter", vim.log.levels.WARN)
            end
        end
        for _, buf in ipairs(vim.api.nvim_list_bufs()) do
            M.highlight(buf)
        end
    end))
end

function M.setup_treesitter()
    local ts = require("nvim-treesitter")
    ts.setup({ install_dir = vim.fn.stdpath("data") .. "/site" })
    vim.treesitter.language.register("json", "jsonc")
    vim.filetype.add({ extension = { cu = "cpp", cuh = "cpp" } })
    local group = vim.api.nvim_create_augroup("ConfigTreesitter", { clear = true })
    vim.api.nvim_create_autocmd({ "FileType", "BufWinEnter" }, {
        group = group,
        callback = function(args) M.highlight(args.buf) end,
    })
    vim.api.nvim_create_autocmd("User", {
        group = group,
        pattern = "MasonToolsUpdateCompleted",
        callback = function()
            if vim.fn.executable("tree-sitter") == 0 then
                notify("tree-sitter CLI 尚未安装成功，解析器将在下次启动时重试。详情见 :Mason", vim.log.levels.WARN)
                return
            end
            M.install_parsers()
        end,
    })
    M.install_parsers()
end

-- 首次安装前只注册配置；下载完成后 enable 会为已有缓冲区重新触发 LSP 启动。
function M.setup_servers(servers)
    local function enable_available()
        for name, config in pairs(servers) do
            if vim.fn.executable(config.cmd[1]) == 1 then
                vim.lsp.enable(name)
            end
        end
    end
    for name, config in pairs(servers) do
        vim.lsp.config(name, config)
    end
    vim.api.nvim_create_autocmd("User", {
        group = vim.api.nvim_create_augroup("ConfigProvisionLsp", { clear = true }),
        pattern = "MasonToolsUpdateCompleted",
        callback = enable_available,
    })
    enable_available()
end

return M
