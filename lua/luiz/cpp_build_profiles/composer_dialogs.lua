local property_composer = require("property_composer")

local COMPACT_MAX_HEIGHT = 14
local COMPACT_MAX_WIDTH = 76

local M

---@class CppBuildComposerDialogs
M = {
    ---@param request PropertyComposer.ComposerRequest
    open = function(request)
        request.on_confirm = M.wrap_with_error_notification(request.on_confirm)
        property_composer.open_property_composer(request)
    end,

    ---@param title string
    ---@param cwd string
    ---@param elements PropertyComposer.Elements
    ---@param confirm fun(values: PropertyComposer.Values)
    ---@param initial? PropertyComposer.Values
    open_compact_composer = function(title, cwd, elements, confirm, initial)
        M.open({
            hide_collection_panel = true,
            max_height = COMPACT_MAX_HEIGHT,
            max_width = COMPACT_MAX_WIDTH,
            definition = { title = title, collections = {}, selector = { collections = {} }, elements = elements },
            environment = { cwd = cwd },
            initial_values = initial,
            on_confirm = confirm,
        })
    end,

    wrap_with_error_notification = function(action)
        return function(...)
            local ok, issue = pcall(action, ...)
            if not ok then
                vim.notify(tostring(issue), vim.log.levels.ERROR, { title = "C/C++ Build Profiles" })
            end
        end
    end,
}

return M
