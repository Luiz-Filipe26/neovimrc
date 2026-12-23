local filesystem = require("basis.filesystem")
local uv = vim.uv

---A complete profile confirmed against the compilation catalog.
---@class CppBuildProfile
---@field language "c"|"c++"
---@field standard string
---@field compiler string
---@field output_file string
---@field source_files string[]
---@field optimization? string
---@field debug_symbols? boolean
---@field warnings? string[]
---@field include_directories? string[]
---@field system_include_directories? string[]
---@field definitions? string[]
---@field undefinitions? string[]
---@field sanitizers? string[]
---@field architecture? string
---@field compiler_arguments? string[]
---@field library_directories? string[]
---@field libraries? string[]
---@field linker_arguments? string[]
---@field run_arguments? string[]
---@field run_directory? string
---@field run_environment? string[]

---@class CppBuildProject
---@field name string
---@field root string
---@field profiles table<string, CppBuildProfile>
---@field associations table<string, string>

---@class CppBuildRegistry
---@field projects table<string, CppBuildProject>

local M, P

---@class CppBuildProjectRegistry
M = {
    ---@return CppBuildRegistry
    load = function()
        local path = P.get_registry_path()
        local stat, issue, code = uv.fs_stat(path)
        if not stat and code == "ENOENT" then
            return { projects = vim.empty_dict() }
        end
        assert(stat, issue)
        local state = vim.json.decode(table.concat(vim.fn.readfile(path), "\n"))
        assert(type(state.projects) == "table", "Invalid C++ build project registry")
        return state
    end,

    ---@param edit fun(state: CppBuildRegistry): any
    update = function(edit)
        local state = M.load()
        local result = edit(state)
        P.save(state)
        return result
    end,

    find_project_for_file = function(state, filename)
        if filename == "" then
            return
        end
        local root = uv.fs_realpath(vim.fs.dirname(filename))
        if not root then
            return
        end
        local projects_by_root = {}
        for id, project in pairs(state.projects) do
            projects_by_root[project.root] = id
        end
        for ancestor in vim.fs.parents(vim.fs.joinpath(root, ".source")) do
            if projects_by_root[ancestor] then
                return projects_by_root[ancestor]
            end
        end
    end,

    ---@param state CppBuildRegistry
    ---@param path string
    ---@param cwd string
    ---@param project_id? string
    ---@param filename? string File whose directory must belong to the root during registration.
    ---@return string? root
    ---@return string? error
    resolve_project_root = function(state, path, cwd, project_id, filename)
        local root, issue = filesystem.canonicalize_path(path, cwd)
        if not root then
            return nil, issue or "Expected an existing directory"
        end
        local stat, stat_issue = filesystem.get_path_info(root, cwd)
        if not stat or stat.type ~= "directory" then
            return nil, stat_issue or "Expected an existing directory"
        end
        for id, registered in pairs(state.projects) do
            if id ~= project_id and registered.root == root then
                return nil, "Directory is already registered: " .. root
            end
        end
        if filename then
            local directory, directory_issue = filesystem.canonicalize_path(vim.fs.dirname(filename), cwd)
            if not directory or not vim.fs.relpath(root, directory) then
                return nil, directory_issue or "Choose an ancestor of the current file"
            end
        end
        return root
    end,
}

---@class CppBuildProjectRegistryPrivate
P = {
    get_registry_path = function()
        return vim.fs.joinpath(vim.fn.stdpath("data"), "cpp_build_profiles", "projects.json")
    end,

    save = function(state)
        local path = P.get_registry_path()
        vim.fn.mkdir(vim.fs.dirname(path), "p")
        local document = vim.json.encode(state) .. "\n"
        assert(filesystem.replace_file_atomically(path, document, { mode = tonumber("600", 8) }))
    end,
}
return M
