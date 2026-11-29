-- Run: nvim --headless --clean -n -i NONE -l tests/cpp_indent_spec.lua
local ok, err = xpcall(function()
    vim.bo.filetype = "cpp"
    dofile("after/ftplugin/cpp.lua")
    local expected = {
        "int main()",
        "{",
        "    if (true)",
        "    {",
        "        while (ready())",
        "        {",
        "            work();",
        "        }",
        "    }",
        "    else",
        "    {",
        "        finish();",
        "    }",
        "}",
    }
    vim.api.nvim_buf_set_lines(0, 0, -1, false, vim.tbl_map(function(line)
        return line:gsub("^%s+", "")
    end, expected))
    vim.cmd("silent normal! gg=G")
    local actual = vim.api.nvim_buf_get_lines(0, 0, -1, false)
    assert(vim.deep_equal(actual, expected), table.concat(actual, "\n"))
    assert(vim.bo.indentexpr == "" and vim.bo.cindent)
    print("PASS: C++ Allman braces align with nested control statements")
end, debug.traceback)
if not ok then
    io.stderr:write(err .. "\n")
    vim.cmd("cquit 1")
end
vim.cmd("qa!")
