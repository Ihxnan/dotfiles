local M = {}
local fallbacks = {
    "It always seems impossible until it's done. — Nelson Mandela",
    "Well done is better than well said. — Benjamin Franklin",
    "Small steps still move you forward.",
    "Make something today that did not exist yesterday.",
    "A difficult problem is an invitation to think differently.",
    "Progress begins with the next attempt.",
    "Stay curious. There is always another way.",
    "Build patiently. Learn constantly.",
    "Every expert was once a beginner.",
    "Turn a little curiosity into a little courage.",
    "The next line might change everything.",
    "Clarity comes one question at a time.",
    "Start small, then keep going.",
    "A mistake can be the beginning of understanding.",
    "Give your ideas a place to begin.",
    "Practice turns confusion into intuition.",
    "Let curiosity lead the way.",
    "Create more than you consume.",
    "One thoughtful step is better than standing still.",
    "Leave room for a surprising solution.",
    "Good things take practice, patience, and another try.",
    "Today's puzzle is tomorrow's intuition.",
    "Keep your eyes on the stars and your hands on the keyboard.",
    "Explore, experiment, and enjoy the discovery.",
}
-- Local generator avoids changing the random state used by other plugins.
local seed = (vim.uv.hrtime() % 2147483646 + vim.fn.getpid()) % 2147483646 + 1
local bag, quote = {}, nil
local busy, timer = false, nil
local function next_local()
    if #bag == 0 then
        for _, value in ipairs(fallbacks) do bag[#bag + 1] = value end
    end
    seed = (seed * 16807) % 2147483647
    local index = seed % #bag + 1
    if bag[index] == quote and #bag > 1 then index = index % #bag + 1 end
    return table.remove(bag, index)
end
quote = next_local()

function M.get()
    return quote
end

function M.fetch(on_update)
    if busy then return end
    local function publish(value)
        quote = value ~= quote and value or next_local()
        if on_update then on_update() end
    end
    if vim.fn.executable("curl") ~= 1 then
        publish(next_local())
        return
    end
    busy = true
    -- Requests are bounded and asynchronous; failures rotate the local pool.
    vim.system({
        "curl", "--fail", "--silent", "--location", "--proto", "=https",
        "--connect-timeout", "2", "--max-time", "5", "--max-filesize", "16384",
        "https://dummyjson.com/quotes/random",
    }, { text = true }, function(result)
        vim.schedule(function()
            busy = false
            local ok, data = pcall(vim.json.decode, result.stdout or "")
            if result.code ~= 0 or not ok or type(data) ~= "table"
                or type(data.quote) ~= "string" or not data.quote:find("%S") then
                publish(next_local())
                return
            end
            local function clean(value)
                return value:gsub("[%c]", " "):gsub("%s+", " "):match("^%s*(.-)%s*$")
            end
            local value = clean(data.quote)
            if type(data.author) == "string" and data.author:find("%S") then
                value = value .. " — " .. clean(data.author)
            end
            publish(value)
        end)
    end)
end

function M.stop()
    if timer then
        timer:stop()
        timer:close()
        timer = nil
    end
end

function M.start(on_update, is_visible)
    M.stop()
    M.fetch(on_update)
    timer = assert(vim.uv.new_timer())
    timer:start(10000, 10000, vim.schedule_wrap(function()
        if not is_visible or is_visible() then M.fetch(on_update) end
    end))
    local group = vim.api.nvim_create_augroup("DashboardQuote", { clear = true })
    vim.api.nvim_create_autocmd("VimLeavePre", { group = group, callback = M.stop })
end

return M
