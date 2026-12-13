local editor_window = require("luiz.property_composer.app.ui.value_editors.support.editor_window")
local keymaps = require("luiz.property_composer.app.keymaps")
local nvim_editor = require("luiz.property_composer.support.nvim_editor")
local formatter = require("luiz.property_composer.app.input_buffer_formatter")

---@class PropertySliderRequest
---@field title string
---@field current_value? number
---@field min? number
---@field max? number
---@field step number
---@field integer? boolean
---@field precision? integer
---@field on_finish fun(value: number?)

---@type PropertyValueWindow?
local active_window
local M, P

---@class PropertySlider
M = {
    ---@param request PropertySliderRequest
    open = function(request)
        assert(request.step > 0 and request.step < math.huge, "Slider step must be positive and finite")
        if request.integer then
            assert(request.step % 1 == 0, "An integer slider requires an integer step")
            request.min = request.min and math.ceil(request.min)
            request.max = request.max and math.floor(request.max)
        elseif request.precision ~= nil then
            assert(request.precision >= 0, "Slider precision must be nonnegative")
        end
        assert(not (request.min and request.max and request.min > request.max), "Slider minimum exceeds maximum")
        local surface = editor_window.open(request.title, 46, 2, request.on_finish)
        active_window = surface
        local initial = request.current_value
        local draft = {
            value = P.clamp(initial or request.min or 0, request.min, request.max),
            has_current_value = initial ~= nil and P.clamp(initial, request.min, request.max) == initial,
        }
        P.render(surface, draft, request)
        keymaps.attach_value_control(surface.buffer, "n", {
            increase = function() P.step(surface, request, draft, 1) end,
            decrease = function() P.step(surface, request, draft, -1) end,
            confirm = function() editor_window.finish(surface, draft.value) end,
            cancel = M.close,
        })
    end,

    close = function()
        local surface = active_window
        active_window = nil
        editor_window.finish(surface, nil)
    end,
}

---@class PropertySliderPrivate
P = {
    clamp = function(value, min, max)
        if min then value = math.max(min, value) end
        if max then value = math.min(max, value) end
        return value
    end,

    step = function(surface, request, draft, direction)
        local next_value = draft.value + direction * request.step
        if math.abs(next_value) < math.huge then
            if not request.integer then
                local decimal_format = "%." .. (request.precision or 6) .. "f"
                next_value = tonumber(vim.fn.printf(decimal_format, next_value))
            end
            draft.value = P.clamp(next_value, request.min, request.max)
            draft.has_current_value = true
            P.render(surface, draft, request)
        end
    end,

    render = function(surface, draft, request)
        local line = formatter.format_value(draft.value)
        if not draft.has_current_value then
            line = line .. " · No valid current value"
        end
        local range = "Step " .. formatter.format_value(request.step)
        if request.min and request.max and request.min < request.max then
            local stops = 20
            local marker = math.floor((draft.value - request.min) / (request.max - request.min) * stops + 0.5)
            if marker == marker then
                range = ("%s %s●%s %s"):format(formatter.format_value(request.min),
                    string.rep("─", marker), string.rep("─", stops - marker), formatter.format_value(request.max))
            end
        end
        nvim_editor.replace_buffer_lines(surface.buffer, { range, line })
    end,
}

return M
