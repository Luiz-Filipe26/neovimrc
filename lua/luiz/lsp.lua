local M = {}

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
