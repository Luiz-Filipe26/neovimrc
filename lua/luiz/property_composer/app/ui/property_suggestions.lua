local input_buffer_formatter = require("luiz.property_composer.app.input_buffer_formatter")
local input_buffer_parser = require("luiz.property_composer.app.input_buffer_parser")
local keymaps = require("luiz.property_composer.app.keymaps")
local nvim_editor = require("luiz.property_composer.support.nvim_editor")
local property_catalog_resolver = require("luiz.property_composer.app.property_catalog_resolver")
local utils = require("luiz.property_composer.support.utils")

---@alias PropertySuggestionsAnchor PropertyComposerEditorPosition
---@alias PropertySuggestionOrigin "automatic"|"explicit"

---@class PropertySuggestionsOpenRequest
---@field anchor PropertySuggestionsAnchor
---@field collection_id PropertyComposer.CollectionId
---@field origin PropertySuggestionOrigin
---@field environment PropertyComposer.Environment
---@field on_select fun(property_id: PropertyComposer.ElementId)
---@field on_select_collection? fun(): PropertyComposer.CollectionId? Select a collection by hint, or return nil.
---@field show_message fun(message: string) Present a temporary message in the document.

---@class PropertySuggestionsSearch: PropertySuggestionsOpenRequest
---@field filter_text string
---@field context PropertyComposer.Context
---@field declared_properties DeclaredDocumentProperties

---@class PropertySuggestionsPopup
---@field anchor PropertySuggestionsAnchor
---@field buffer integer
---@field window? integer
---@field resume_insert boolean
---@field candidates PropertyCatalogEntry[]
---@field request PropertySuggestionsSearch

---@type PropertySuggestionsPopup?
local active_popup
---@type PropertySuggestionsSearch?
local unmatched_search
local M, P

---@class PropertySuggestions
M = {
    ---Open suggestions anchored to the position where editing began.
    ---@param request PropertySuggestionsOpenRequest
    open = function(request)
        M.close()
        local prefix = nvim_editor.get_cursor_line_prefix(request.anchor.window)
        local filter_text = input_buffer_parser.parse_line(prefix) or ""
        P.present_search(P.read_search(request, filter_text), request.origin == "explicit")
    end,

    ---Dismiss the suggestions interaction and return to the editing surface.
    close = function()
        unmatched_search = nil
        local popup = active_popup
        if popup then
            P.close_popup(popup, popup.resume_insert)
        end
    end,

    ---Continue an unmatched search when the document filter changes.
    ---@param buffer integer
    observe_document = function(buffer)
        local refresh = utils.coalesce_scheduled(function()
            if vim.api.nvim_get_current_buf() == buffer then
                P.refresh_unmatched_search()
            end
        end)
        vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI", "CursorMoved", "CursorMovedI" }, {
            buffer = buffer,
            callback = function()
                if unmatched_search then
                    refresh()
                end
            end,
        })
        vim.api.nvim_create_autocmd("BufLeave", {
            buffer = buffer,
            callback = function()
                unmatched_search = nil
            end,
        })
        vim.api.nvim_create_autocmd("ModeChanged", {
            buffer = buffer,
            callback = function()
                local event = vim.v.event
                ---@cast event {old_mode: string, new_mode: string}
                if nvim_editor.is_in_insert_mode(event.old_mode)
                    and not nvim_editor.is_in_insert_mode(event.new_mode)
                then
                    unmatched_search = nil
                end
            end,
        })
    end,

    ---Use the newly selected collection if the user is refining an unmatched search.
    ---@param collection_id PropertyComposer.CollectionId
    update_search_collection = function(collection_id)
        P.refresh_unmatched_search(collection_id)
    end,

    ---@return boolean
    is_open = function()
        local popup = active_popup
        return popup ~= nil and popup.window ~= nil and vim.api.nvim_win_is_valid(popup.window)
    end,
}

---@class PropertySuggestionsPrivate
P = {
    ---@param request PropertySuggestionsOpenRequest
    ---@param filter_text string
    ---@return PropertySuggestionsSearch
    read_search = function(request, filter_text)
        local buffer = vim.api.nvim_win_get_buf(request.anchor.window)
        local _, values, declared_properties = input_buffer_parser.parse_document(nvim_editor.get_buffer_text(buffer))
        return vim.tbl_extend("force", request, {
            filter_text = filter_text,
            context = { document_property_values = values, environment = request.environment },
            declared_properties = declared_properties,
        })
    end,

    ---@param search PropertySuggestionsSearch
    ---@param report_empty boolean
    present_search = function(search, report_empty)
        unmatched_search = nil
        local candidates = P.resolve_candidates(search)
        if #candidates > 0 then
            P.open_candidates(search, candidates)
        elseif report_empty then
            P.wait_for_filter_change(search)
        end
    end,

    ---@param collection_id? PropertyComposer.CollectionId
    refresh_unmatched_search = function(collection_id)
        local search = unmatched_search
        if not search then
            return
        end

        local window = search.anchor.window
        local anchor = nvim_editor.get_cursor_position(window)
        local value_column = input_buffer_parser.get_value_assignment_column(nvim_editor.get_cursor_line(window))
        if anchor.row ~= search.anchor.row or (value_column and anchor.column >= value_column) then
            unmatched_search = nil
            return
        end

        local filter_text = input_buffer_parser.parse_line(nvim_editor.get_cursor_line_prefix(window)) or ""
        collection_id = collection_id or search.collection_id
        if filter_text ~= search.filter_text or collection_id ~= search.collection_id then
            local request = vim.tbl_extend("force", search, { anchor = anchor, collection_id = collection_id })
            P.present_search(P.read_search(request, filter_text), true)
        end
    end,

    ---@param request PropertySuggestionsSearch
    ---@return PropertyCatalogEntry[]
    resolve_candidates = function(request)
        return property_catalog_resolver.get_property_suggestions(
            request.collection_id,
            request.filter_text,
            request.context,
            request.origin == "automatic" and request.declared_properties or nil
        )
    end,

    ---@param request PropertySuggestionsSearch
    ---@param candidates PropertyCatalogEntry[]
    open_candidates = function(request, candidates)
        local lines = P.format_candidate_lines(candidates, request)
        local config = P.fit_popup_window(request.anchor, lines)
        if not config then
            return
        end

        local popup = {
            anchor = vim.deepcopy(request.anchor),
            buffer = nvim_editor.create_display_buffer(),
            resume_insert = nvim_editor.is_in_insert_mode(),
            candidates = candidates,
            request = request,
        }
        active_popup = popup

        local opened, failure = pcall(P.open_popup_window, popup, config, lines)
        if not opened then
            M.close()
            error(failure, 0)
        end
    end,

    ---@param popup PropertySuggestionsPopup
    ---@param resume_insert boolean
    close_popup = function(popup, resume_insert)
        active_popup = nil
        nvim_editor.close_window_and_discard_buffer(popup.window, popup.buffer)
        nvim_editor.restore_editing_focus(popup.anchor, resume_insert)
    end,

    ---Wait on the document for a change to the filter or collection.
    ---@param search PropertySuggestionsSearch
    wait_for_filter_change = function(search)
        unmatched_search = search
        if search.filter_text ~= "" then
            search.show_message("No matching properties")
        elseif search.origin == "automatic" then
            search.show_message("No remaining properties in this collection")
        else
            search.show_message("No properties in this collection")
        end
    end,

    ---@param popup PropertySuggestionsPopup
    ---@param config vim.api.keyset.win_config
    ---@param lines string[]
    open_popup_window = function(popup, config, lines)
        nvim_editor.replace_buffer_lines(popup.buffer, lines)
        P.attach_popup_keymaps(popup)

        if popup.resume_insert then
            vim.cmd.stopinsert()
        end
        local window = nvim_editor.open_window(popup.buffer, true, config, { wrap = false })
        popup.window = window
        vim.wo[window].cursorline = true
        local selected_row = P.find_selection_row(popup.candidates, popup.request)
        nvim_editor.move_cursor_to_line_start(window, selected_row)

        nvim_editor.on_resize_while_buffer_exists(popup.buffer, { scope = "editor" }, function()
            P.resize_popup(popup)
        end)
        nvim_editor.on_buffer_wipeout(popup.buffer, function()
            if active_popup == popup then
                active_popup = nil
            end
        end)
    end,

    ---@param popup PropertySuggestionsPopup
    attach_popup_keymaps = function(popup)
        keymaps.attach_property_suggestions(popup.buffer, {
            next_item = function()
                P.move_selection(popup, 1)
            end,
            previous_item = function()
                P.move_selection(popup, -1)
            end,
            confirm = function()
                P.confirm_selection(popup)
            end,
            cancel = M.close,
            select_collection = function()
                P.select_collection(popup)
            end,
        })
    end,

    ---@param popup PropertySuggestionsPopup
    select_collection = function(popup)
        local select_by_hint = popup.request.on_select_collection
        if not select_by_hint then
            return
        end

        local collection_id = select_by_hint()
        if collection_id and active_popup == popup and M.is_open() then
            P.refresh_collection(popup, collection_id)
        end
    end,

    ---Refresh suggestions in place, keeping the original anchor.
    ---@param popup PropertySuggestionsPopup
    ---@param collection_id PropertyComposer.CollectionId
    refresh_collection = function(popup, collection_id)
        local request = vim.tbl_extend("force", popup.request, { collection_id = collection_id })
        local row = nvim_editor.get_cursor_row(popup.window)
        local selected_candidate = popup.candidates[row]
        local candidates = P.resolve_candidates(request)
        if #candidates == 0 then
            P.close_popup(popup, popup.resume_insert)
            P.wait_for_filter_change(request)
            return
        end

        local lines = P.format_candidate_lines(candidates, request)
        local config = P.fit_popup_window(popup.anchor, lines)
        if not config then
            M.close()
            return
        end

        popup.request = request
        popup.candidates = candidates
        vim.api.nvim_win_set_config(popup.window, config)
        nvim_editor.replace_buffer_lines(popup.buffer, lines)
        local selected_row = P.find_selection_row(candidates, request, selected_candidate)
        nvim_editor.move_cursor_to_line_start(popup.window, selected_row)
    end,

    ---@param popup PropertySuggestionsPopup
    confirm_selection = function(popup)
        local row = nvim_editor.get_cursor_row(popup.window)
        local candidate = popup.candidates[row]
        if candidate then
            local on_select = popup.request.on_select
            P.close_popup(popup, false)
            on_select(candidate.id)
        end
    end,

    ---@param popup PropertySuggestionsPopup
    ---@param offset integer
    move_selection = function(popup, offset)
        if #popup.candidates > 0 then
            local row = nvim_editor.get_cursor_row(popup.window)
            local next_row = math.max(1, math.min(row + offset, #popup.candidates))
            nvim_editor.move_cursor_to_line_start(popup.window, next_row)
        end
    end,

    ---@param candidates PropertyCatalogEntry[]
    ---@param request PropertySuggestionsSearch
    ---@param previous_candidate? PropertyCatalogEntry
    ---@return integer
    find_selection_row = function(candidates, request, previous_candidate)
        local first_unconfigured
        for row, candidate in ipairs(candidates) do
            if previous_candidate and candidate.id == previous_candidate.id then
                return row
            end
            if not request.declared_properties[candidate.id] then
                first_unconfigured = first_unconfigured or row
            end
        end
        return first_unconfigured or 1
    end,

    ---@param candidates PropertyCatalogEntry[]
    ---@param request PropertySuggestionsSearch
    ---@return string[]
    format_candidate_lines = function(candidates, request)
        local max_width = nvim_editor.get_max_rounded_float_width()
        local values = request.context.document_property_values
        local lines = {}
        for row, candidate in ipairs(candidates) do
            lines[row] = P.format_candidate_line(
                candidate, values[candidate.id], request.declared_properties[candidate.id] == true, max_width
            )
        end
        return lines
    end,

    ---@param candidate PropertyCatalogEntry
    ---@param value PropertyComposer.Value?
    ---@param is_declared boolean
    ---@param max_width integer
    ---@return string
    format_candidate_line = function(candidate, value, is_declared, max_width)
        local line = candidate.id
        if value ~= nil then
            local declaration, value_column = input_buffer_formatter.format_declaration(candidate.id, value)
            line = utils.to_single_line(declaration)
            if vim.fn.strdisplaywidth(line) > max_width then
                return P.abbreviate_value(candidate.id, line, value_column, max_width)
            end
        elseif is_declared then
            line = line .. " [no value]"
            if vim.fn.strdisplaywidth(line) > max_width then
                return P.abbreviate_value(candidate.id, line, #candidate.id + 1, max_width)
            end
        end

        local label = utils.to_single_line(candidate.element.label)
        if label ~= candidate.id then
            local separator = is_declared and "  ·  " or "  "
            local labeled_line = line .. separator .. label
            if vim.fn.strdisplaywidth(labeled_line) > max_width then
                return line
            end
            line = labeled_line
        end
        if candidate.element.description then
            local description = utils.to_single_line(candidate.element.description)
            local described_line = line .. "  —  " .. description
            if vim.fn.strdisplaywidth(described_line) <= max_width then
                line = described_line
            end
        end
        return line
    end,

    ---Abbreviate the value to fit the popup, retaining the identifier.
    ---@param property_id PropertyComposer.ElementId
    ---@param line string
    ---@param value_column integer Zero-based byte column where the value begins.
    ---@param max_width integer
    ---@return string
    abbreviate_value = function(property_id, line, value_column, max_width)
        local prefix = line:sub(1, value_column)
        local value_text = line:sub(value_column + 1)
        local preview = utils.abbreviate_text(value_text, max_width, prefix)
        if preview then
            return preview
        end

        local abbreviated = property_id .. " …"
        return vim.fn.strdisplaywidth(abbreviated) <= max_width and abbreviated or property_id
    end,

    ---@param anchor PropertySuggestionsAnchor
    ---@param lines string[]
    ---@return vim.api.keyset.win_config?
    fit_popup_window = function(anchor, lines)
        return nvim_editor.fit_anchored_window(anchor, {
            width = math.max(1, nvim_editor.get_max_display_width(lines)),
            height = #lines,
        })
    end,

    ---@param popup PropertySuggestionsPopup
    resize_popup = function(popup)
        local lines = P.format_candidate_lines(popup.candidates, popup.request)
        local config = P.fit_popup_window(popup.anchor, lines)
        if not config then
            -- Close after VimResized so BufWipeout can release the resize listener.
            vim.schedule(function()
                if active_popup == popup then
                    M.close()
                end
            end)
            return
        end

        local row = nvim_editor.get_cursor_row(popup.window)
        vim.api.nvim_win_set_config(popup.window, config)
        nvim_editor.replace_buffer_lines(popup.buffer, lines)
        nvim_editor.move_cursor_to_line_start(popup.window, row)
    end,
}

return M
