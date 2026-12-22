local filesystem = require("basis.filesystem")
local M

---@class CMakeBootstrapProjectPathResolver
M = {
    ---Resolve the destination beneath the existing parent directory.
    ---@param directory_name string
    ---@param parent_directory string
    ---@param cwd string
    ---@return string? directory
    ---@return string? issue Always present when the directory cannot be resolved.
    resolve_project_directory = function(directory_name, parent_directory, cwd)
        local parent, issue = M.resolve_parent_directory(parent_directory, cwd)
        if not parent then return nil, issue end
        return vim.fs.joinpath(parent, directory_name)
    end,

    ---Resolve the existing directory that will contain the new project.
    ---@param path string
    ---@param cwd string
    ---@return string? directory
    ---@return string? issue Always present when the parent directory cannot be resolved.
    resolve_parent_directory = function(path, cwd)
        local absolute, issue = filesystem.resolve_absolute_path(path, cwd)
        if not absolute then return nil, issue end
        local parent = filesystem.canonicalize_path(absolute, cwd)
        local stat = parent and filesystem.get_path_info(parent, cwd)
        if not stat or stat.type ~= "directory" then
            return nil, "Expected an existing parent directory: " .. absolute
        end
        return parent
    end,

    ---Resolve an executable compiler path for the personal preset.
    ---@param path string
    ---@param cwd string
    ---@return string? compiler
    ---@return string? issue Always present when the compiler cannot be resolved.
    resolve_compiler = function(path, cwd)
        local absolute, issue = filesystem.resolve_absolute_path(path, cwd)
        if not absolute then return nil, issue end
        local stat = filesystem.get_path_info(absolute, cwd)
        if not stat or stat.type ~= "file" or vim.fn.executable(absolute) ~= 1 then
            return nil, "Expected an executable compiler file: " .. absolute
        end

        -- Preserve the executable's filename. Compiler drivers can behave differently
        -- depending on the name used to invoke them, as with clang and clang++.
        local parent = filesystem.canonicalize_path(vim.fs.dirname(absolute), cwd)
        if not parent then return nil, "Could not resolve compiler path: " .. absolute end
        return vim.fs.joinpath(parent, vim.fs.basename(absolute))
    end,
}

return M
