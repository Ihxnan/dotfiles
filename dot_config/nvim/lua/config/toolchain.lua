local M = {}

-- 竞赛运行、GDB、DAP 共用标准；项目构建仍由自己的构建系统决定。
function M.compiler(ft)
    if ft == "c" then
        return "gcc", "-std=gnu17"
    end
    return "g++", "-std=gnu++20"
end

-- 只为竞赛目录提供无编译数据库时的兜底参数，不改全局 clangd YAML。
-- 可在加载配置前通过 vim.g.competition_roots 指定其他竞赛目录。
function M.clangd_before_init(params, config)
    local roots = vim.g.competition_roots or { "~/WorkSpace", "~/Github/Template" }
    local root = params.rootUri and vim.uri_to_fname(params.rootUri) or config.root_dir
    if not root then
        local filename = vim.api.nvim_buf_get_name(0)
        root = filename ~= "" and vim.fs.dirname(filename) or nil
    end
    if not root then
        return
    end
    root = vim.fs.normalize(root)
    for _, path in ipairs(roots) do
        path = vim.fs.normalize(vim.fn.expand(path))
        if root == path or vim.startswith(root, path .. "/") then
            local _, standard = M.compiler(vim.bo.filetype)
            params.initializationOptions = vim.tbl_deep_extend("force", params.initializationOptions or {}, {
                fallbackFlags = { standard },
            })
            return
        end
    end
end

return M
