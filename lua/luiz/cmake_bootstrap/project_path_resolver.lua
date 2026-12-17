local uv = vim.uv
local M, P

---@class CMakeBootstrapProjectPathResolver
M = {
    ---Resolve the destination beneath the existing parent directory.
    ---@param directory_name string
    ---@param parent_directory string
    ---@param cwd string
    ---@return string? directory
    ---@return string? issue
    resolve_project_directory = function(directory_name, parent_directory, cwd)
        local parent, issue = M.resolve_parent_directory(parent_directory, cwd)
        if not parent then return nil, issue end
        return vim.fs.joinpath(parent, directory_name)
    end,

    ---Resolve the existing directory that will contain the new project.
    ---@param path string
    ---@param cwd string
    ---@return string? directory
    ---@return string? issue
    resolve_parent_directory = function(path, cwd)
        local absolute = P.resolve_absolute_path(path, cwd)
        local parent = uv.fs_realpath(absolute)
        local stat = parent and uv.fs_stat(parent)
        if not stat or stat.type ~= "directory" then
            return nil, "Expected an existing parent directory: " .. absolute
        end
        return parent
    end,

    ---Resolve an executable compiler path for the personal preset.
    ---@param path string
    ---@param cwd string
    ---@return string? compiler
    ---@return string? issue
    resolve_compiler = function(path, cwd)
        local absolute = P.resolve_absolute_path(path, cwd)
        local stat = uv.fs_stat(absolute)
        if not stat or stat.type ~= "file" or vim.fn.executable(absolute) ~= 1 then
            return nil, "Expected an executable compiler file: " .. absolute
        end

        -- Preserve the executable's filename. Compiler drivers can behave differently
        -- depending on the name used to invoke them, as with clang and clang++.
        local parent = uv.fs_realpath(vim.fs.dirname(absolute))
        if not parent then return nil, "Could not resolve compiler path: " .. absolute end
        return vim.fs.joinpath(parent, vim.fs.basename(absolute))
    end,
}

---@class CMakeBootstrapProjectPathResolverPrivate
P = {
    ---@param path string
    ---@param cwd string
    ---@return string
    resolve_absolute_path = function(path, cwd)
        if path:sub(1, 2) == "~/" then
            return vim.fs.joinpath(vim.fn.expand("~"), path:sub(3))
        end
        if vim.fn.isabsolutepath(path) == 1 then return path end
        return vim.fs.joinpath(cwd, path)
    end,
}

return M
