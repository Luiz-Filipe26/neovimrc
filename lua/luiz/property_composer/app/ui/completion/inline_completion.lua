local nvim_editor = require("luiz.property_composer.support.nvim_editor")
local utils = require("luiz.property_composer.support.utils")

local MAX_ROWS = 2
local INDENT = "  "
local SEPARATOR = "    "
local namespace = nvim_editor.create_namespace_ctx()

---@class PropertyInlineCandidate
---@field label string
---@field text string Replacement text supplied to the host.

---@class PropertyInlineCompletionTarget
---@field row integer
---@field column integer Cursor column in bytes.
---@field query string
---@field automatic boolean Whether typing should open the choices.
---@field candidates fun(): PropertyInlineCandidate[]
---@field insert fun(text: string)

---@class PropertyInlineCompletionRequest
---@field window integer
---@field get_target fun(): PropertyInlineCompletionTarget?
---@field set_preview_height? fun(rows: integer): integer Returns space available below the text.

---@class PropertyInlineCompletion
---@field buffer integer
---@field request PropertyInlineCompletionRequest
---@field target? PropertyInlineCompletionTarget
---@field dismissed? PropertyInlineCompletionTarget
---@field candidates PropertyInlineCandidate[]
---@field focused integer
---@field visible_rows integer

local M, P

---@class PropertyInlineCompletionModule
M = {
    ---Attach editable-value completion without installing keymaps on the host.
    ---@param buffer integer
    ---@param request PropertyInlineCompletionRequest
    ---@return PropertyInlineCompletion
    attach = function(buffer, request)
        local completion = { buffer = buffer, request = request, candidates = {}, focused = 1, visible_rows = 0 }
        vim.api.nvim_create_autocmd({ "TextChangedI", "CursorMovedI" }, {
            buffer = buffer,
            callback = function() P.refresh(completion, false) end,
        })
        vim.api.nvim_create_autocmd("ModeChanged", {
            buffer = buffer,
            callback = function()
                local event = vim.v.event
                ---@cast event {new_mode: string}
                if not nvim_editor.is_in_insert_mode(event.new_mode) then
                    M.dismiss(completion)
                end
            end,
        })
        vim.api.nvim_create_autocmd("BufLeave", {
            buffer = buffer,
            callback = function() M.dismiss(completion) end,
        })
        local resize = vim.api.nvim_create_autocmd("WinResized", {
            callback = function()
                if completion.target and vim.tbl_contains(vim.v.event.windows or {}, request.window) then
                    P.render(completion)
                end
            end,
        })
        nvim_editor.observe_buffer(buffer, {
            on_end = function() vim.api.nvim_del_autocmd(resize) end,
        })
        return completion
    end,

    ---Move the focus, or open advisory choices on explicit request.
    ---@return boolean handled
    move = function(completion, direction)
        local was_visible = completion.visible_rows > 0
        P.refresh(completion, not was_visible)
        if completion.visible_rows == 0 then
            return false
        end
        if was_visible then
            completion.focused = (completion.focused - 1 + direction) % #completion.candidates + 1
            P.render(completion)
        end
        return true
    end,

    ---@return boolean handled
    accept = function(completion)
        if completion.visible_rows == 0 then
            return false
        end
        P.refresh(completion, false)
        local target = completion.target
        local candidate = completion.candidates[completion.focused]
        if completion.visible_rows == 0 or not target or not candidate then
            return false
        end
        M.dismiss(completion)
        nvim_editor.close_undo_block(completion.buffer)
        target.insert(candidate.text)
        nvim_editor.close_undo_block(completion.buffer)
        completion.dismissed = completion.request.get_target()
        return true
    end,

    ---@return boolean handled
    dismiss = function(completion)
        local was_visible = completion.visible_rows > 0
        completion.dismissed = completion.target or completion.dismissed
        completion.target = nil
        completion.candidates = {}
        P.clear_preview(completion)
        return was_visible
    end,
}

---@class PropertyInlineCompletionPrivate
P = {
    refresh = function(completion, explicit)
        if vim.api.nvim_get_current_win() ~= completion.request.window or not nvim_editor.is_in_insert_mode() then
            return
        end
        local target = completion.request.get_target()
        if not target then
            M.dismiss(completion)
            completion.dismissed = nil
            return
        end
        local previous = completion.target
        if previous and P.same_target(previous, target) then
            if explicit and completion.visible_rows == 0 then
                P.render(completion)
            end
            return
        end
        if not explicit and P.same_target(completion.dismissed, target) then
            return
        end
        if not explicit and not target.automatic and not previous then
            return
        end

        completion.dismissed = nil
        completion.target = target
        completion.candidates = target.candidates()
        completion.focused = 1
        P.render(completion)
    end,

    same_target = function(first, second)
        return first ~= nil and first.row == second.row and first.column == second.column and first.query == second.query
    end,

    clear_preview = function(completion)
        if completion.visible_rows == 0 then
            return
        end
        completion.visible_rows = 0
        namespace:clear_buffer(completion.buffer)
        if completion.request.set_preview_height then
            completion.request.set_preview_height(0)
        end
    end,

    render = function(completion)
        if #completion.candidates == 0 then
            P.clear_preview(completion)
            return
        end
        local window = completion.request.window
        local width = nvim_editor.get_window_text_width(window) - #INDENT
        if width <= 0 then
            P.clear_preview(completion)
            return
        end
        local labels = {}
        for index, candidate in ipairs(completion.candidates) do
            labels[index] = utils.abbreviate_text(utils.to_single_line(candidate.label), width) or ""
        end
        local lines, layout = utils.wrap_items(labels, width, SEPARATOR)
        local selected_row, selected = utils.find_text_layout_item(layout, completion.focused)
        local visible_rows = math.min(#lines, MAX_ROWS)
        if completion.request.set_preview_height then
            visible_rows = math.min(visible_rows, completion.request.set_preview_height(visible_rows))
        else
            visible_rows = math.min(visible_rows, vim.api.nvim_win_get_height(window) - 1)
        end
        if visible_rows < 1 then
            P.clear_preview(completion)
            return
        end
        local first_row = math.floor((selected_row - 1) / visible_rows) * visible_rows + 1
        local virtual_lines = {}
        for row = first_row, math.min(#lines, first_row + visible_rows - 1) do
            local line = lines[row]
            if row == selected_row then
                virtual_lines[#virtual_lines + 1] = {
                    { INDENT .. line:sub(1, selected.start_column), "Pmenu" },
                    { line:sub(selected.start_column + 1, selected.end_column), "PmenuSel" },
                    { line:sub(selected.end_column + 1), "Pmenu" },
                }
            else
                virtual_lines[#virtual_lines + 1] = { { INDENT .. line, "Pmenu" } }
            end
        end
        completion.visible_rows = visible_rows
        namespace:clear_buffer(completion.buffer)
        namespace:set_virtual_lines(completion.buffer, { row = completion.target.row, lines = virtual_lines })
        P.reveal_preview(window, completion.target.row, #virtual_lines)
    end,

    reveal_preview = function(window, row, rows)
        vim.api.nvim_win_call(window, function()
            if vim.fn.winline() + rows > vim.api.nvim_win_get_height(window) then
                local view = vim.fn.winsaveview()
                view.topline = row
                view.topfill = 0
                vim.fn.winrestview(view)
            end
        end)
    end,
}

return M
