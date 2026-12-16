local M = {}
M.environment = vim.fn.stdpath("data") .. "/notebook-tools"
M.project = vim.fn.stdpath("config") .. "/tools/notebook"

-- Set before lazy.nvim loads the Python provider or registers remote plugins.
function M.prepare()
    M.default_python = M.default_python or vim.fn.exepath("python3")
    vim.g.python3_host_prog = M.environment .. "/bin/python"
    local bin = M.environment .. "/bin"
    if not vim.list_contains(vim.split(vim.env.PATH or "", ":", { plain = true }), bin) then
        -- Expose jupytext without replacing the user's python3 and pip for Mason.
        vim.env.PATH = (vim.env.PATH or "") .. ":" .. bin
    end
end

function M.set_python(buf, python)
    if not vim.api.nvim_buf_is_valid(buf) or vim.fn.executable(python) ~= 1 then return end
    vim.b[buf].notebook_python = python
    for _, client in ipairs(vim.lsp.get_clients({ bufnr = buf, name = "pyright" })) do
        client.settings = vim.tbl_deep_extend("force", client.settings or client.config.settings or {}, {
            python = { pythonPath = python },
        })
        client.config.settings = client.settings
        client:notify("workspace/didChangeConfiguration", { settings = client.settings })
    end
end

function M.project_python(buf, root)
    -- A Notebook may live below a larger workspace. Search from its own
    -- directory, rather than assuming the LSP workspace root owns the venv.
    local filename = vim.api.nvim_buf_get_name(buf)
    local start = filename ~= "" and vim.fs.dirname(filename) or root or vim.fn.getcwd()
    for dir in vim.fs.parents(start .. "/_") do
        for _, name in ipairs({ ".venv", "venv", ".env" }) do
            local python = dir .. "/" .. name .. "/bin/python"
            if vim.fn.executable(python) == 1 then return python, dir end
        end
    end
    if vim.env.VIRTUAL_ENV then
        local python = vim.env.VIRTUAL_ENV .. "/bin/python"
        if vim.fn.executable(python) == 1 then return python, vim.env.VIRTUAL_ENV end
    end
end

function M.python_for_buffer(buf, root)
    local selected = vim.b[buf].notebook_python
    if selected then return selected end
    local python = M.project_python(buf, root)
    if python then return python end
    return M.default_python or vim.fn.exepath("python3")
end

-- Discover on every invocation, so new/moved project environments need no
-- manual kernelspec registration or Neovim restart.
function M.init_kernel()
    local buf = vim.api.nvim_get_current_buf()
    local python, project = M.project_python(buf)
    local function current()
        return vim.api.nvim_buf_is_valid(buf) and vim.api.nvim_get_current_buf() == buf
    end
    local function launch(name, shared)
        if not current() then return end
        vim.api.nvim_cmd({ cmd = "MoltenInit", args = shared and { "shared", name } or { name } }, {})
    end
    vim.system({ M.environment .. "/bin/python", "-c",
        "import json; from jupyter_client.kernelspec import KernelSpecManager; "
            .. "print(json.dumps(KernelSpecManager().get_all_specs()))",
    }, { text = true }, vim.schedule_wrap(function(result)
        if not current() then return end
        local ok, specs = pcall(vim.json.decode, result.stdout or "")
        if result.code ~= 0 or not ok or type(specs) ~= "table" then
            vim.notify("读取 Jupyter 内核失败：" .. (result.stderr or ""), vim.log.levels.ERROR)
            return
        end
        local choices = {}
        if python then
            choices[#choices + 1] = { project = true, label = "当前项目: " .. project .. "  [" .. python .. "]" }
        end
        for _, name in ipairs(vim.fn.sort(vim.tbl_keys(specs))) do
            local spec = specs[name].spec
            local executable = spec.argv and spec.argv[1]
            -- Ignore our auto registrations and stale absolute interpreter paths.
            if not name:match("^nvim%-project%-") and executable
                and (not executable:match("^/") or vim.fn.executable(executable) == 1) then
                choices[#choices + 1] = { name = name, label = (spec.display_name or name) .. " (" .. name .. ")" }
            end
        end
        for _, name in ipairs(vim.fn.MoltenRunningKernels()) do
            choices[#choices + 1] = { name = name, shared = true, label = "共享运行中的内核: " .. name }
        end
        if #choices == 0 then
            vim.notify("未找到内核。请在项目中运行 uv add --dev ipykernel，创建 .venv 后重试", vim.log.levels.WARN)
            return
        end
        vim.ui.select(choices, { prompt = "选择 Notebook 内核", format_item = function(item) return item.label end }, function(choice)
            if not choice or not current() then return end
            if not choice.project then launch(choice.name, choice.shared); return end
            local name = "nvim-project-" .. vim.fn.sha256(python):sub(1, 16)
            -- Only register after selection. Use the exact venv interpreter,
            -- never resolve another Python through uv or the provider's PATH.
            vim.system({ python, "-c", "import ipykernel" }, { text = true }, vim.schedule_wrap(function(check)
                if not current() then return end
                if check.code ~= 0 then
                    vim.notify("项目内核不可用：" .. python .. "\n请在 " .. project
                        .. " 中运行 uv add --dev ipykernel 后重试。\n" .. (check.stderr or ""), vim.log.levels.WARN)
                    return
                end
                vim.system({ python, "-m", "ipykernel", "install", "--prefix", M.environment,
                    "--name", name, "--display-name", "Python (" .. vim.fs.basename(project) .. ")",
                }, { text = true }, vim.schedule_wrap(function(registered)
                    if not current() then return end
                    if registered.code ~= 0 then
                        vim.notify("注册项目内核失败：" .. (registered.stderr or ""), vim.log.levels.ERROR)
                        return
                    end
                    launch(name)
                end))
            end))
        end)
    end))
end

function M.sync_kernel(buf, kernel)
    if type(kernel) ~= "string" then return end
    vim.system({ M.environment .. "/bin/python", "-c",
        "import json,sys; from jupyter_client.kernelspec import KernelSpecManager; "
            .. "specs=KernelSpecManager().get_all_specs(); name=sys.argv[1]; "
            .. "name=name if name in specs else name.rsplit('_',1)[0]; "
            .. "print(json.dumps(specs.get(name,{}).get('spec',{}).get('argv',[])))", kernel,
    }, { text = true }, function(result)
        if result.code ~= 0 then return end
        local ok, argv = pcall(vim.json.decode, result.stdout or "")
        -- Only local Python kernels with an explicit interpreter are reliable.
        if not ok or type(argv) ~= "table" or type(argv[1]) ~= "string"
            or not argv[1]:match("^/") then return end
        vim.schedule(function() M.set_python(buf, argv[1]) end)
    end)
end

function M.install()
    if vim.fn.executable("uv") == 0 then error("Notebook 需要 uv：请先安装 https://docs.astral.sh/uv/") end
    local result = vim.system({ "uv", "sync", "--locked", "--project", M.project }, {
        text = true, env = { UV_PROJECT_ENVIRONMENT = M.environment },
    }):wait(600000)
    if result.code ~= 0 then
        error("Notebook 工具安装失败（可能下载超时），可重试 :Lazy build molten-nvim："
            .. (result.stderr or "") .. " [exit " .. tostring(result.code) .. "]")
    end
    -- Molten writes connection files below Jupyter's data directory even when
    -- JupyterLab has never been launched on this machine.
    local runtime = vim.system({ M.environment .. "/bin/python", "-c",
        "from pathlib import Path; from jupyter_core.paths import jupyter_data_dir; "
            .. "(Path(jupyter_data_dir()) / 'runtime').mkdir(parents=True, exist_ok=True, mode=0o700)",
    }, { text = true }):wait(10000)
    if runtime.code ~= 0 then error("创建 Jupyter runtime 目录失败：" .. (runtime.stderr or "")) end
end

-- Ranges are inclusive; Markdown cells must never be sent to Python.
function M.cell(lines, cursor)
    local first, last, markdown = 1, #lines, false
    for i, line in ipairs(lines) do
        if line:match("^# %%%%") then
            if i <= cursor then
                first, markdown = i + 1, line:find("[markdown]", 1, true) ~= nil
            else
                last = i - 1
                break
            end
        end
    end
    return first, last, markdown
end

function M.run_cell()
    local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
    local first, last, markdown = M.cell(lines, vim.api.nvim_win_get_cursor(0)[1])
    if markdown then vim.notify("这是 Markdown 单元格，无需执行"); return end
    if first > last or not table.concat(vim.list_slice(lines, first, last), "\n"):find("%S") then return end
    vim.fn.MoltenEvaluateRange(first, last)
end

function M.cells(lines, cursor)
    local ranges, first = {}, 1
    while first <= #lines do
        local start, last, markdown = M.cell(lines, first)
        if not markdown and start <= last
            and table.concat(vim.list_slice(lines, start, last), "\n"):find("%S") then
            ranges[#ranges + 1] = { start, last }
        end
        if cursor and cursor <= last then break end
        first = last + 1
    end
    return ranges
end

function M.run_cells(to_current)
    local buf = vim.api.nvim_get_current_buf()
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    local ranges = M.cells(lines, to_current and vim.api.nvim_win_get_cursor(0)[1] or nil)
    if #ranges == 0 then return end
    local kernels = vim.fn.MoltenRunningKernels(true)
    if #kernels == 0 then
        vim.notify("请先用 <leader>ji 启动内核，等待 ready 后再批量执行", vim.log.levels.WARN)
        return
    end
    local tick = vim.api.nvim_buf_get_changedtick(buf)
    local function execute(kernel)
        if not kernel then return end
        if vim.api.nvim_get_current_buf() ~= buf or vim.api.nvim_buf_get_changedtick(buf) ~= tick then
            vim.notify("缓冲区已变化，请重新执行", vim.log.levels.WARN)
            return
        end
        for _, range in ipairs(ranges) do
            -- Use one explicit kernel for the entire batch. Jupyter queues
            -- these requests in order; Molten keeps a separate output region.
            vim.fn.MoltenEvaluateRange(kernel, range[1], range[2])
        end
    end
    if #kernels == 1 then execute(kernels[1])
    else vim.ui.select(kernels, { prompt = "选择批量执行内核" }, execute) end
end

function M.move(direction)
    local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
    local cursor = vim.api.nvim_win_get_cursor(0)[1]
    for i = cursor + direction, direction > 0 and #lines or 1, direction do
        if lines[i]:match("^# %%%%") then
            vim.api.nvim_win_set_cursor(0, { i, 0 })
            return
        end
    end
end

function M.save_output()
    if vim.fn.expand("%:e") ~= "ipynb" then
        vim.notify("请在 .ipynb 缓冲区导出输出", vim.log.levels.WARN)
        return
    end
    vim.cmd.write()
    vim.cmd("MoltenExportOutput!")
end

function M.setup()
    vim.api.nvim_create_user_command("NotebookNew", function(args)
        local path = vim.fn.fnamemodify(vim.fn.expand(args.args), ":p")
        if not path:match("%.ipynb$") then error("文件名必须以 .ipynb 结尾") end
        if vim.uv.fs_stat(path) then error("文件已存在：" .. path) end
        vim.fn.mkdir(vim.fs.dirname(path), "p")
        local notebook = {
            nbformat = 4, nbformat_minor = 5,
            metadata = {
                kernelspec = { name = "python3", display_name = "Python 3", language = "python" },
                language_info = { name = "python" },
            },
            cells = { {
                cell_type = "code", id = "first-cell", metadata = vim.empty_dict(),
                source = { "print('Hello, Notebook!')" }, outputs = {}, execution_count = vim.NIL,
            } },
        }
        vim.fn.writefile({ vim.json.encode(notebook) }, path)
        vim.cmd.edit(vim.fn.fnameescape(path))
    end, { nargs = 1, complete = "file", desc = "创建 Python Notebook" })
    local group = vim.api.nvim_create_augroup("ConfigNotebook", { clear = true })
    vim.api.nvim_create_autocmd("User", {
        group = group, pattern = "MoltenKernelReady",
        callback = function(ev) M.sync_kernel(ev.buf, ev.data and ev.data.kernel_id) end,
    })
    vim.api.nvim_create_autocmd("LspAttach", {
        group = group,
        callback = function(ev)
            local python = vim.b[ev.buf].notebook_python
            if python then M.set_python(ev.buf, python) end
        end,
    })
    vim.api.nvim_create_user_command("NotebookPython", function(args)
        local python = vim.fn.expand(args.args)
        if vim.fn.executable(python) ~= 1 then error("Python 解释器不可执行：" .. python) end
        M.set_python(vim.api.nvim_get_current_buf(), python)
    end, { nargs = 1, complete = "file", desc = "指定 Notebook 的 Pyright Python 解释器" })
    vim.api.nvim_create_autocmd("FileType", {
        group = group, pattern = "python",
        callback = function(ev)
            if vim.api.nvim_buf_get_name(ev.buf):match("%.ipynb$") then
                M.set_python(ev.buf, M.python_for_buffer(ev.buf))
                local ok, lines = pcall(vim.fn.readfile, vim.api.nvim_buf_get_name(ev.buf))
                if ok then
                    local decoded, data = pcall(vim.json.decode, table.concat(lines, "\n"))
                    local spec = decoded and type(data) == "table" and data.metadata and data.metadata.kernelspec
                    if spec and spec.language == "python" then M.sync_kernel(ev.buf, spec.name) end
                end
            end
            local function map(mode, key, action, desc)
                vim.keymap.set(mode, "<leader>j" .. key, action, { buffer = ev.buf, silent = true, desc = "Notebook: " .. desc })
            end
            map("n", "i", M.init_kernel, "检测项目环境并选择内核")
            map("n", "r", M.run_cell, "执行当前 # %% 单元格")
            map("n", "a", function() M.run_cells(true) end, "从开头执行到当前单元格")
            map("n", "A", function() M.run_cells(false) end, "执行所有单元格")
            map("x", "r", ":<C-u>MoltenEvaluateVisual<cr>", "执行选区")
            map("n", "l", "<cmd>MoltenEvaluateLine<cr>", "执行当前行")
            map("n", "n", function() M.move(1) end, "下一单元格")
            map("n", "p", function() M.move(-1) end, "上一单元格")
            map("n", "o", "<cmd>MoltenShowOutput<cr>", "显示输出")
            map("n", "e", "<cmd>noautocmd MoltenEnterOutput<cr>", "进入输出窗口")
            map("n", "h", "<cmd>MoltenHideOutput<cr>", "隐藏输出")
            map("n", "s", M.save_output, "保存 Notebook 及执行输出")
            map("n", "u", "<cmd>MoltenImportOutput<cr>", "导入已保存输出")
            map("n", "x", "<cmd>MoltenInterrupt<cr>", "中断执行")
            map("n", "k", "<cmd>MoltenRestart<cr>", "重启内核")
        end,
    })
end

function M.setup_jupytext(opts)
    -- The upstream default creates a sibling .py, which may already be source
    -- code. Use a per-notebook cache instead, leaving project .py files alone.
    -- Separate sessions so an interrupted editor cannot leave a stale .py
    -- that wins over a newer notebook on the next launch.
    local cache = vim.fn.stdpath("cache") .. "/jupytext/"
        .. vim.fn.getpid() .. "-" .. tostring(vim.uv.hrtime())
    vim.fn.mkdir(cache, "p")
    vim.api.nvim_create_autocmd("VimLeavePre", {
        once = true, callback = function() vim.fn.delete(cache, "rf") end,
    })
    require("jupytext.utils").get_jupytext_file = function(filename, extension)
        local absolute = vim.fs.normalize(vim.fn.fnamemodify(filename, ":p"))
        return cache .. "/" .. vim.fn.sha256(absolute) .. "." .. extension
    end
    -- Only jupytext.nvim's setup still uses the legacy table validation API.
    local setup = require("jupytext").setup
    local env = getfenv(setup)
    local function validate(spec, ...)
        if type(spec) ~= "table" then return vim.validate(spec, ...) end
        for name, args in pairs(spec) do
            vim.validate(name, args[1], args[2], args[3])
        end
    end
    local api = setmetatable({ validate = validate }, { __index = vim })
    setfenv(setup, setmetatable({ vim = api }, { __index = env }))
    local ok, err = pcall(setup, opts)
    setfenv(setup, env)
    if not ok then error(err, 0) end
end

return M
