---@class ActionSourceItem
---@field label string
---@field documentation? string
---@field on_confirm fun()
---@field kind? number
---@field filter? fun(before_cursor: string, entire_line: string, context: table): boolean
---@field preselect? number
---@field filterText? string Defaults to matching any typed text when `is_applicable` is given.
---@field is_applicable? fun(): boolean Evaluated whenever the menu is filtered, unlike `filter`, which runs once per request.

---@class ActionSourceOpts
---@field items ActionSourceItem[]
---@field priority? number
---@field group_index? number
---@field get_trigger_characters? fun(): string[]

local M = {}

--- Registers an "action" type source that does not insert text, but executes on_confirm.
---@param name string
---@param filetypes string[]
---@param opts ActionSourceOpts
---@return boolean success
function M.register_action_source(name, filetypes, opts)
    local ok_cmp, cmp = pcall(require, "cmp")
    if not ok_cmp then return false end

    -- Register listener directly, no internal flag
    cmp.event:on("confirm_done", function(event)
        local item = event.entry:get_completion_item()
        if event.entry.source.name == name and item.data and type(item.data.on_confirm) == "function" then
            item.data.on_confirm()
        end
    end)

    local function make_empty_textedit(context)
        local row = context.cursor.row - 1
        local col = context.cursor.col - 1
        return {
            newText = "",
            range = {
                start = { line = row, character = col },
                ["end"] = { line = row, character = col },
            },
        }
    end

    local source = {}

    function source:get_position_encoding_kind()
        return "utf-8"
    end

    function source:get_trigger_characters()
        return opts.get_trigger_characters and opts.get_trigger_characters() or {}
    end

    local has_dynamic_items = vim.iter(opts.items):any(function(item)
        return item.is_applicable ~= nil
    end)

    function source:complete(params, callback)
        local context = params.context
        local line = context.cursor_line
        local before_cursor = line:sub(1, context.cursor.col - 1)
        local typed = before_cursor:sub(params.offset)

        local items = {}
        for _, item in ipairs(opts.items) do
            if not item.filter or item.filter(before_cursor, line, context) ~= false then
                local filter_text = item.filterText
                if not filter_text and item.is_applicable then
                    -- Applicability replaces text matching. The typed text goes last
                    -- so that it matches without cmp's prefix bonus, keeping real
                    -- suggestions for that text above the action.
                    filter_text = item.label .. " " .. typed
                end
                items[#items + 1] = {
                    label = item.label,
                    kind = item.kind or cmp.lsp.CompletionItemKind.Text,
                    documentation = item.documentation,
                    textEdit = make_empty_textedit(context),
                    data = { on_confirm = item.on_confirm, is_applicable = item.is_applicable },
                    preselect = item.preselect,
                    filterText = filter_text,
                }
            end
        end
        -- An incomplete response keeps cmp from caching the filtered items and
        -- renews the typed text on each keystroke.
        callback({ items = items, isIncomplete = has_dynamic_items })
    end

    cmp.register_source(name, source)
    local sources = vim.deepcopy(cmp.get_config().sources)
    sources[#sources + 1] = {
        name = name,
        group_index = opts.group_index,
        priority = opts.priority or 9999,
        entry_filter = function(entry)
            local is_applicable = entry:get_completion_item().data.is_applicable
            return not is_applicable or is_applicable()
        end,
    }
    cmp.setup.filetype(filetypes, { sources = sources })
    return true
end

return M
