-- Source identity includes the full absolute path and extension. Legacy data is
-- copied once for its first owner; originals remain available as a backup.
local M = { DATA_ROOT = vim.fn.expand("~") .. "/Data" }

function M.parts(bufnr)
    local name = vim.api.nvim_buf_get_name(bufnr or 0)
    local abs = name ~= "" and vim.fs.normalize(vim.fn.fnamemodify(name, ":p")) or "unnamed"
    return vim.fn.sha256(abs), vim.fn.fnamemodify(abs, ":t")
end

local function directory(bufnr)
    local identity, filename = M.parts(bufnr)
    local dir = vim.fs.joinpath(M.DATA_ROOT, "sources", identity)
    local marker = dir .. "/.legacy-imported"
    if vim.fn.filereadable(marker) == 1 then return dir, filename end
    vim.fn.mkdir(dir, "p")
    local source = vim.api.nvim_buf_get_name(bufnr or 0)
    local parent = vim.fn.fnamemodify(source, ":h:t")
    local stem = vim.fn.fnamemodify(source, ":t:r")
    local legacy = vim.fs.joinpath(M.DATA_ROOT, parent)
    local candidates = {}
    if source ~= "" and vim.fn.isdirectory(legacy) == 1 then
        local pattern = "^" .. stem:gsub("(%W)", "%%%1") .. "%.%d+%.([a-z]+)$"
        for name, kind in vim.fs.dir(legacy) do
            local ext = name:match(pattern)
            if kind == "file" and (name == stem .. ".txt" or ext == "in" or ext == "out") then
                candidates[#candidates + 1] = name
            end
        end
    end
    if #candidates > 0 then
        local owner_file = legacy .. "/." .. stem .. ".nvim-owner"
        local fd = vim.uv.fs_open(owner_file, "wx", 384)
        if fd then
            assert(vim.uv.fs_write(fd, identity, 0))
            vim.uv.fs_close(fd)
        end
        local owner = table.concat(vim.fn.readfile(owner_file), "\n")
        if owner == identity then
            for _, name in ipairs(candidates) do
                local target = dir .. "/" .. filename .. name:sub(#stem + 1)
                if not vim.uv.fs_stat(target) then
                    assert(vim.uv.fs_copyfile(legacy .. "/" .. name, target, 1))
                end
            end
        else
            vim.notify("旧样例已归属另一源文件，请重新收题或手动复制：" .. legacy .. "/" .. stem, vim.log.levels.WARN)
        end
    end
    vim.fn.writefile({ source }, dir .. "/source-path.txt")
    vim.fn.writefile({}, marker)
    return dir, filename
end

function M.test_file(bufnr, n, ext)
    local dir, filename = directory(bufnr)
    return dir .. "/" .. filename .. "." .. (n or 1) .. "." .. ext
end

function M.in_file(bufnr, n) return M.test_file(bufnr, n, "in") end
function M.out_file(bufnr, n) return M.test_file(bufnr, n, "out") end

function M.clear_tests(bufnr)
    local dir, filename = directory(bufnr)
    local pattern = "^" .. filename:gsub("(%W)", "%%%1") .. "%.%d+%.([a-z]+)$"
    local deleted = 0
    for name, kind in vim.fs.dir(dir) do
        local ext = name:match(pattern)
        if kind ~= "directory" and (ext == "in" or ext == "out") then
            if vim.fn.delete(dir .. "/" .. name) == 0 then deleted = deleted + 1 end
        end
    end
    return deleted
end

function M.txt_file(bufnr)
    local dir, filename = directory(bufnr)
    return dir .. "/" .. filename .. ".txt"
end

function M.ensure_dir(path) vim.fn.mkdir(vim.fs.dirname(path), "p") end
return M
