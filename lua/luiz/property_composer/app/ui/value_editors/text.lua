local editor_window = require("luiz.property_composer.app.ui.value_editors.support.editor_window")
local formatter = require("luiz.property_composer.app.input_buffer_formatter")
local inline_completion = require("luiz.property_composer.app.ui.completion.inline_completion")
local keymaps = require("luiz.property_composer.app.keymaps")
local nvim_editor = require("luiz.property_composer.support.nvim_editor")
local parser = require("luiz.property_composer.app.input_buffer_parser")
local path_completion = require("luiz.property_composer.app.ui.completion.path_completion")

local WINDOW_WIDTH = 64
local WINDOW_HEIGHT = 1

---@class PropertyTextEditorRequest
---@field title string
---@field scalar_type PropertyComposer.ScalarType
---@field current_value? PropertyComposer.Scalar
---@field placeholder? string
---@field path? PropertyComposer.PathEditor
---@field environment? PropertyComposer.Environment
---@field on_finish fun(value: PropertyComposer.Scalar?)

---@type PropertyValueWindow?
local active_window
local M, P
local placeholder_marks = nvim_editor.create_namespace_ctx()

---@class PropertyTextEditor
M = {
    ---@param request PropertyTextEditorRequest
    open = function(request)
        local surface = editor_window.open(request.title, WINDOW_WIDTH, WINDOW_HEIGHT, request.on_finish)
        active_window = surface
        local initial = P.initial_text(request.current_value)
        nvim_editor.initialize_editable_buffer(surface.buffer, initial)
        local completion = request.path and P.attach_paths(surface, request.path, request.environment.cwd)
        P.attach_actions(surface, request, completion)
        P.show_placeholder(surface, request.placeholder)
        if nvim_editor.is_in_insert_mode() then
            -- The prior Insert mode ends when the opening keymap returns.
            vim.schedule(function()
                if surface.on_finish then
                    P.start_typing(surface)
                end
            end)
        else
            P.start_typing(surface)
        end
    end,

    close = function()
        local surface = active_window
        active_window = nil
        editor_window.finish(surface, nil)
    end,
}

---@class PropertyTextEditorPrivate
P = {
    ---@param surface PropertyValueWindow
    start_typing = function(surface)
        local last_row = vim.api.nvim_buf_line_count(surface.buffer)
        local last_line = nvim_editor.get_buffer_line(surface.buffer, last_row)
        nvim_editor.start_insert_at({ window = surface.window, row = last_row, column = #last_line })
    end,

    initial_text = function(value)
        if value == nil then return "" end
        if type(value) == "string" then return value end
        return formatter.format_value(value)
    end,

    attach_paths = function(surface, path, cwd)
        return path_completion.attach(surface.buffer, {
            window = surface.window,
            cwd = cwd,
            kind = path.kind,
            get_target = function()
                local position = nvim_editor.get_cursor_position(surface.window)
                local lines = vim.api.nvim_buf_get_lines(surface.buffer, 0, position.row, true)
                lines[position.row] = lines[position.row]:sub(1, position.column)
                return {
                    row = position.row, column = position.column, prefix = table.concat(lines, "\n"),
                    insert = function(text)
                        local replacement = vim.split(text, "\n", { plain = true })
                        vim.api.nvim_buf_set_text(surface.buffer, 0, 0,
                            position.row - 1, position.column, replacement)
                        vim.api.nvim_win_set_cursor(surface.window, { #replacement, #replacement[#replacement] })
                    end,
                }
            end,
            set_preview_height = function(rows)
                local height = 1 + rows
                if surface.height ~= height then
                    return editor_window.resize(surface, height) - 1
                end
                return vim.api.nvim_win_get_height(surface.window) - 1
            end,
        })
    end,

    attach_actions = function(surface, request, completion)
        keymaps.attach_value_control(surface.buffer, { "n", "i" }, {
            next_item = completion and function()
                return inline_completion.move(completion, 1)
            end,
            previous_item = completion and function()
                return inline_completion.move(completion, -1)
            end,
            confirm = function()
                if not completion or not inline_completion.accept(completion) then
                    P.confirm(surface, request)
                end
            end,
            cancel = function()
                if not completion or not inline_completion.dismiss(completion) then
                    M.close()
                end
            end,
        })
    end,

    show_placeholder = function(surface, placeholder)
        if not placeholder then return end
        local function update()
            placeholder_marks:clear_buffer(surface.buffer)
            if nvim_editor.get_buffer_text(surface.buffer) == "" then
                vim.api.nvim_buf_set_extmark(surface.buffer, placeholder_marks.id, 0, 0, {
                    virt_text = { { placeholder, "Comment" } },
                    virt_text_pos = "overlay",
                })
            end
        end
        vim.api.nvim_create_autocmd({ "TextChangedI", "TextChanged" }, { buffer = surface.buffer, callback = update })
        update()
    end,

    confirm = function(surface, request)
        local text = nvim_editor.get_buffer_text(surface.buffer)
        local value, error_message = P.read_value(text, request)
        if error_message then
            vim.api.nvim_win_set_config(surface.window, { title = " " .. error_message .. " " })
            return
        end
        editor_window.finish(surface, value)
    end,

    read_value = function(text, request)
        local path = request.path
        if path and not path_completion.accepts_path(text, request.environment.cwd, path.kind, path.allow_new) then
            return nil, path.allow_new == false and ("Expected an existing " .. path.kind)
                or ("Expected a " .. path.kind .. " or a new path")
        end
        local kind = request.scalar_type
        if kind == "string" or kind == "color" then
            return text
        end
        if text:find("\n", 1, true) then
            return nil, "Expected a single value"
        end
        local value, issue = parser.parse_value(text)
        local lua_type = kind == "integer" and "number" or kind
        if issue or type(value) ~= lua_type or (kind == "integer" and value % 1 ~= 0) then
            return nil, "Expected " .. kind
        end
        return value
    end,
}

return M
