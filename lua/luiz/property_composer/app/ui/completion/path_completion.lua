local inline_completion = require("luiz.property_composer.app.ui.completion.inline_completion")

---@class PropertyPathTarget
---@field row integer
---@field column integer
---@field prefix string
---@field insert fun(text: string)

---@class PropertyPathCompletionRequest
---@field window integer
---@field cwd string
---@field kind PropertyComposer.PathKind
---@field get_target fun(): PropertyPathTarget?
---@field set_preview_height? fun(rows: integer): integer

local M, P

---@class PropertyPathCompletion
M = {
    ---Attach path completion to an editable buffer.
    ---@param buffer integer
    ---@param request PropertyPathCompletionRequest
    ---@return PropertyInlineCompletion
    attach = function(buffer, request)
        return inline_completion.attach(buffer, {
            window = request.window,
            set_preview_height = request.set_preview_height,
            get_target = function()
                local target = request.get_target()
                if not target or not target.prefix:find("/", 1, true) then
                    return nil
                end
                return {
                    row = target.row,
                    column = target.column,
                    query = target.prefix,
                    automatic = true,
                    candidates = function() return M.candidates(target.prefix, request.cwd, request.kind) end,
                    insert = target.insert,
                }
            end,
        })
    end,

    ---Find paths matching the portion of the last segment already typed.
    ---Directories are also offered for file targets so the user can descend.
    ---@param prefix string
    ---@param cwd string
    ---@param kind PropertyComposer.PathKind
    ---@return PropertyInlineCandidate[]
    candidates = function(prefix, cwd, kind)
        local directory, partial = prefix:match("^(.-)([^/]*)$")
        local absolute = P.resolve(directory, cwd)
        local scan = vim.uv.fs_scandir(absolute)
        local candidates = {}
        if not scan then
            return candidates
        end
        while true do
            local name, file_type = vim.uv.fs_scandir_next(scan)
            if not name then break end
            if name:sub(1, #partial) == partial and (name:sub(1, 1) ~= "." or partial:sub(1, 1) == ".") then
                local is_directory = file_type == "directory"
                if file_type == "link" or not file_type then
                    local stat = vim.uv.fs_stat(vim.fs.joinpath(absolute, name))
                    is_directory = stat ~= nil and stat.type == "directory"
                end
                if is_directory or kind == "file" then
                    local label = name .. (is_directory and "/" or "")
                    candidates[#candidates + 1] = { label = label, text = directory .. label }
                end
            end
        end
        table.sort(candidates, function(a, b) return a.label < b.label end)
        return candidates
    end,

    ---Accept a path of the requested kind, or an unused path when creation is allowed.
    ---@param path string
    ---@param cwd string
    ---@param kind PropertyComposer.PathKind
    ---@param allow_new? boolean Defaults to true.
    ---@return boolean
    accepts_path = function(path, cwd, kind, allow_new)
        if path == "" then return allow_new ~= false end
        local absolute_path = P.resolve(path, cwd)
        local stat, _, stat_error = vim.uv.fs_stat(absolute_path)
        if stat then
            return stat.type == kind
        end
        if allow_new == false or stat_error ~= "ENOENT" then
            return false
        end
        -- A dangling symlink still occupies the path.
        local _, _, link_error = vim.uv.fs_lstat(absolute_path)
        return link_error == "ENOENT"
    end,
}

---@class PropertyPathCompletionPrivate
P = {
    resolve = function(path, cwd)
        if path:sub(1, 2) == "~/" then
            return vim.fs.joinpath(vim.fn.expand("~"), path:sub(3))
        end
        if path:sub(1, 1) == "/" then
            return path
        end
        return vim.fs.joinpath(cwd, path)
    end,
}

return M
