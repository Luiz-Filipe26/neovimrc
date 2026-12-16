local M = {}
local restarting = {}

function M.restart_client(client)
    local id = client.id
    if restarting[id] or not vim.lsp.get_client_by_id(id) then
        return
    end

    local config = client.config
    local buffers = {}
    for bufnr in pairs(client.attached_buffers) do
        buffers[bufnr] = vim.api.nvim_buf_get_name(bufnr)
    end

    restarting[id] = true
    local deadline = vim.uv.hrtime() + 5 * 1e9

    local function start_after_exit()
        if vim.v.exiting ~= vim.NIL then
            restarting[id] = nil
            return
        end
        if vim.lsp.get_client_by_id(id) then
            if vim.uv.hrtime() >= deadline then
                restarting[id] = nil
                vim.notify(("Timed out waiting for %s to stop"):format(client.name), vim.log.levels.WARN)
            else
                vim.defer_fn(start_after_exit, 50)
            end
            return
        end

        restarting[id] = nil
        local open_buffers = {}
        for bufnr, name in pairs(buffers) do
            if vim.api.nvim_buf_is_loaded(bufnr) and vim.api.nvim_buf_get_name(bufnr) == name then
                table.insert(open_buffers, bufnr)
            end
        end
        if #open_buffers == 0 then return end

        local new_id = vim.lsp.start(config, { attach = false })
        if new_id then
            for _, bufnr in ipairs(open_buffers) do
                vim.lsp.buf_attach_client(bufnr, new_id)
            end
        end
    end

    client:stop()
    vim.schedule(start_after_exit)
end

local function prefer_single_line_definitions(items)
    return vim.tbl_filter(function(item)
        if item.end_lnum <= item.lnum then
            return true
        end

        return not vim.iter(items):any(function(other)
            return other.bufnr == item.bufnr
                and other.lnum == other.end_lnum
                and item.lnum <= other.lnum
                and other.lnum <= item.end_lnum
        end)
    end, items)
end

function M.go_to_definition()
    local origin_window = vim.api.nvim_get_current_win()
    local from = vim.fn.getpos(".")
    from[1] = vim.api.nvim_get_current_buf()
    local tagname = vim.fn.expand("<cword>")

    vim.lsp.buf.definition({
        on_list = function(list)
            list.items = prefer_single_line_definitions(list.items)
            vim.fn.setqflist({}, " ", list)

            if #list.items == 1 then
                vim.fn.settagstack(origin_window, { items = { { tagname = tagname, from = from } } }, "t")
                vim.cmd.cfirst()
            else
                vim.cmd("botright copen")
            end
        end,
    })
end

return M
