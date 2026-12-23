local cmp = require("cmp")

local EMMET_CLIENT = "emmet_language_server"
local EMMET_FILETYPES = { html = true, javascriptreact = true, typescriptreact = true }

return {
    setup = function()
        local interaction
        local group = vim.api.nvim_create_augroup("LuizEmmetCompletion", { clear = true })

        local function interaction_matches_cursor()
            return interaction ~= nil
                and interaction.buffer == vim.api.nvim_get_current_buf()
                and interaction.changedtick == vim.api.nvim_buf_get_changedtick(interaction.buffer)
                and vim.deep_equal(interaction.cursor, vim.api.nvim_win_get_cursor(0))
        end

        local function end_interaction()
            if interaction then
                interaction = nil
                -- cmp.complete() would clear these options by starting another
                -- request, even if the user just dismissed the menu.
                require("cmp.config").set_onetime({})
            end
        end

        vim.api.nvim_create_autocmd("User", {
            group = group,
            pattern = "CmpRegisterSource",
            callback = function(event)
                local registered = cmp.get_registered_sources()[event.data.source_id]
                if not registered or registered.name ~= "nvim_lsp" then return end

                -- The registration event is public. The source wrapper and its
                -- cmp-nvim-lsp client belong to those plugins' implementations.
                -- Keep the registration ID so cmp-nvim-lsp still owns its lifetime.
                local adapter = registered.source
                if adapter.client.name ~= EMMET_CLIENT then return end
                registered.name = "emmet"
                local is_available = adapter.is_available
                adapter.is_available = function(self)
                    return interaction_matches_cursor() and is_available(self)
                end
            end,
        })

        cmp.event:on("menu_opened", function()
            if interaction_matches_cursor() then interaction.menu_opened = true end
        end)
        cmp.event:on("menu_closed", function()
            -- Filtering can report an empty list before the first response arrives.
            if interaction and interaction.menu_opened then end_interaction() end
        end)
        vim.api.nvim_create_autocmd({ "TextChangedI", "TextChangedP", "CursorMovedI" }, {
            group = group,
            callback = function()
                if not interaction_matches_cursor() then end_interaction() end
            end,
        })
        -- Restore the normal sources before cmp handles the first typed character.
        vim.api.nvim_create_autocmd({ "InsertCharPre", "InsertLeave", "WinLeave" }, {
            group = group,
            callback = end_interaction,
        })

        return function()
            local displayed_source
            if interaction_matches_cursor() and interaction.menu_opened and cmp.visible() then
                local entry = cmp.get_entries()[1]
                displayed_source = entry and entry.source.name
            end
            end_interaction()

            if not EMMET_FILETYPES[vim.bo.filetype] then
                cmp.complete()
                return
            end

            local sources = vim.deepcopy(cmp.get_config().sources)
            local first_group, last_group = 0, 0
            for _, source in ipairs(sources) do
                local index = source.group_index or 0
                first_group = math.min(first_group, index)
                last_group = math.max(last_group, index)
            end
            local emmet_first = displayed_source ~= nil and displayed_source ~= "emmet"
            sources[#sources + 1] = {
                name = "emmet",
                group_index = emmet_first and first_group - 1 or last_group + 1,
            }

            cmp.close()
            interaction = {
                buffer = vim.api.nvim_get_current_buf(),
                changedtick = vim.api.nvim_buf_get_changedtick(0),
                cursor = vim.api.nvim_win_get_cursor(0),
                menu_opened = false,
            }
            cmp.complete({ config = { sources = sources } })
        end
    end,
}
