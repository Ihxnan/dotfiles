local M = {}

-- 运行器明确使用 Bash，不能依赖 vim.fn.shellescape() 对 &shell（如 fish）的转义。
function M.quote(value)
    return "'" .. tostring(value):gsub("'", "'\\''") .. "'"
end

return M
