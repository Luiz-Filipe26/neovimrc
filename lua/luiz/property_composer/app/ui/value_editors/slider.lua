local editor_window = require("luiz.property_composer.app.ui.value_editors.support.editor_window")
local keymaps = require("luiz.property_composer.app.keymaps")
local nvim_editor = require("luiz.property_composer.support.nvim_editor")
local formatter = require("luiz.property_composer.app.input_buffer_formatter")
local utils = require("luiz.property_composer.support.utils")

local WINDOW_WIDTH = 46
local WINDOW_HEIGHT = 2
local DEFAULT_DECIMAL_PRECISION = 6
local SLIDER_STOPS = 20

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
        local surface = editor_window.open(request.title, WINDOW_WIDTH, WINDOW_HEIGHT, request.on_finish)
        active_window = surface
        local initial = request.current_value
        local draft = {
            value = utils.clamp(initial or request.min or 0, request.min, request.max),
            has_current_value = initial ~= nil and utils.clamp(initial, request.min, request.max) == initial,
        }
        P.render(surface, draft, request)
        keymaps.attach_value_control(surface.buffer, "n", {
            adjust = function(steps) P.step(surface, request, draft, steps) end,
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
    step = function(surface, request, draft, steps)
        local next_value = draft.value + steps * request.step
        if math.abs(next_value) < math.huge then
            if not request.integer then
                local decimal_format = "%." .. (request.precision or DEFAULT_DECIMAL_PRECISION) .. "f"
                next_value = tonumber(vim.fn.printf(decimal_format, next_value))
            end
            draft.value = utils.clamp(next_value, request.min, request.max)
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
            local marker = math.floor((draft.value - request.min) / (request.max - request.min) * SLIDER_STOPS + 0.5)
            if marker == marker then
                range = ("%s %s●%s %s"):format(formatter.format_value(request.min),
                    string.rep("─", marker), string.rep("─", SLIDER_STOPS - marker), formatter.format_value(request.max))
            end
        end
        nvim_editor.replace_buffer_lines(surface.buffer, { range, line })
    end,
}

return M
