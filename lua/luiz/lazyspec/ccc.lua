local COMPLETION_CLIENTS = {
    css = "tailwind_css_language_mode",
    scss = "cssls",
    less = "cssls",
    html = "html",
}

-- Returns the 0-based start column of the literal touching the cursor. The end
-- is included because CccPick misses a literal that ends right before the cursor.
local function find_color_literal_start()
    local row, col = unpack(vim.api.nvim_win_get_cursor(0))
    -- Internal to ccc.nvim: the same detection CccPick uses, for a whole line.
    for _, literal in ipairs(require("ccc.handler.picker").info_in_range(0, row - 1, row)) do
        local start_col, end_col = literal.range[2], literal.range[4]
        if start_col <= col and col <= end_col then return start_col end
    end
end

local function open_color_picker(core)
    local row, col = unpack(vim.api.nvim_win_get_cursor(0))
    local literal_start = find_color_literal_start()
    if literal_start then
        vim.api.nvim_win_set_cursor(0, { row, literal_start })
        vim.cmd.CccPick()
    else
        local prefix = vim.api.nvim_get_current_line():sub(1, col):match("[#$@%w_-]*$")
        if prefix == "" then
            vim.api.nvim_feedkeys(vim.keycode("<Plug>(ccc-insert)"), "m", false)
            return
        end
        core:pick()
        -- core.range is internal to ccc.nvim. It is only applied on confirmation,
        -- so canceling keeps the prefix.
        core.range[2] = col - #prefix
    end
    vim.cmd.stopinsert()
end

-- cmp ignores the first key typed after entering Insert or moving the cursor,
-- and closes the menu on a space. The first letter of a value is included so that
-- the action follows it even when cmp ignores that key. Closing the menu fires
-- none of these events, so it stays closed until the cursor moves.
local function open_color_suggestions_automatically()
    local cmp = require("cmp")
    local filetypes = { css = true, scss = true, less = true }
    vim.api.nvim_create_autocmd({ "InsertEnter", "CursorMovedI" }, {
        group = vim.api.nvim_create_augroup("LuizColorSuggestions", { clear = true }),
        callback = vim.schedule_wrap(function()
            if not filetypes[vim.bo.filetype] or vim.fn.mode() ~= "i" then return end
            local col = vim.api.nvim_win_get_cursor(0)[2]
            local before_cursor = vim.api.nvim_get_current_line():sub(1, col)
            if before_cursor:find(":%s?%a?$") or find_color_literal_start() then cmp.complete() end
        end),
    })
end

local function register_color_picker_action(core)
    local cmp = require("cmp")
    local color_kind = cmp.lsp.CompletionItemKind.Color

    -- cmp.get_registered_sources() is public. The fields read from its sources,
    -- including `entries`, and the cmp-nvim-lsp client are not a documented API.
    local function find_css_source()
        local client_name = COMPLETION_CLIENTS[vim.bo.filetype]
        for _, source in pairs(cmp.get_registered_sources()) do
            if source.name == "nvim_lsp" and source.source.client.name == client_name
                and source:is_available()
            then
                return source
            end
        end
    end

    local function server_offers_colors()
        local source = find_css_source()
        return source ~= nil and vim.iter(source.entries):any(function(entry)
            local item = entry:get_completion_item()
            -- Variables holding colors are suggested for every property.
            return item.kind == color_kind and not item.label:find("^[-$@]")
        end)
    end

    require("luiz.cmp_actions").register_action_source("color_picker_source", vim.tbl_keys(COMPLETION_CLIENTS), {
        group_index = 1,
        priority = 10,
        get_trigger_characters = function()
            local source = find_css_source()
            return source and source:get_trigger_characters() or {}
        end,
        items = {
            {
                label = " Color Picker",
                documentation = "Opens ccc.nvim color picker",
                kind = color_kind,
                is_applicable = function()
                    -- Servers return nothing inside a complete literal.
                    return find_color_literal_start() ~= nil or server_offers_colors()
                end,
                on_confirm = function() open_color_picker(core) end,
            },
        },
    })
end

return {
    "uga-rosa/ccc.nvim",
    dependencies = { "VonHeikemen/lsp-zero.nvim" },
    config = function()
        local core = require("ccc").setup({ lsp = false })
        if vim.env.NVIM_THIN ~= "1" then
            register_color_picker_action(core)
            open_color_suggestions_automatically()
        end
    end,
}
