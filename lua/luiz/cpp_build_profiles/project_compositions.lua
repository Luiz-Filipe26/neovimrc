local core = require("basis.core")
local filesystem = require("basis.filesystem")
local dialogs = require("luiz.cpp_build_profiles.composer_dialogs")
local registry = require("luiz.cpp_build_profiles.project_registry")

local M, P

---@class CppBuildProjectCompositions
M = {
    register_current_project = function()
        P.register_project(P.get_current_filename())
    end,

    ---@param action fun(id: string, filename: string)
    with_project = function(action)
        local file = P.get_current_filename()
        local id = registry.find_project_for_file(registry.load(), file)
        if id then
            action(id, file)
        else
            P.register_project(file, function(created)
                action(created, file)
            end)
        end
    end,

    relocate_project = function()
        local state = registry.load()
        local choices = {}
        for id, project in pairs(state.projects) do
            choices[#choices + 1] = { value = id, label = project.name, description = project.root }
        end
        assert(#choices > 0, "There are no registered projects")
        table.sort(choices, function(a, b)
            return a.label == b.label and a.description < b.description or a.label < b.label
        end)
        local cwd = vim.fn.getcwd()
        local filename = vim.api.nvim_buf_get_name(0)
        dialogs.open_compact_composer("Relocate C/C++ Project", cwd, {
            project = {
                type = "enum",
                label = "Registered project",
                required = true,
                options = choices,
                editor = { type = "single_select" },
            },
            root = P.create_root_property(filename, nil, function(path, context)
                local selected_project = context.document_property_values.project
                local project_id = type(selected_project) == "string" and selected_project or nil
                local root, issue = registry.resolve_project_root(registry.load(), path, cwd, project_id)
                return root ~= nil, issue
            end),
        }, function(values)
            ---@cast values {project: string, root: string}
            registry.update(function(current)
                local project = assert(current.projects[values.project], "Project no longer exists")
                project.root = assert(registry.resolve_project_root(current, values.root, cwd, values.project))
            end)
            vim.notify("Updated the registered project directory")
        end)
    end,
}

---@class CppBuildProjectCompositionsPrivate
P = {
    get_current_filename = function()
        local filename = vim.api.nvim_buf_get_name(0)
        assert(filename ~= "" and vim.bo.buftype == "", "Open a project file first")
        return filename
    end,

    ---@param file string
    ---@param on_registered? fun(id: string)
    register_project = function(file, on_registered)
        local cwd = vim.fs.dirname(file)
        local ancestors = { cwd }
        for directory in vim.fs.parents(cwd) do
            ancestors[#ancestors + 1] = directory
        end
        dialogs.open_compact_composer("Register C/C++ Project", cwd, {
            directory = P.create_root_property(file, ancestors, function(path)
                local root, issue = registry.resolve_project_root(registry.load(), path, cwd, nil, file)
                return root ~= nil, issue
            end),
            name = {
                type = "string",
                label = "Project name",
                required = true,
                constraints = { min_length = 1 },
                default = function(context)
                    local directory = context.document_property_values.directory
                    local resolved_directory = type(directory) == "string"
                        and filesystem.canonicalize_path(directory, cwd)
                    return vim.fs.basename(resolved_directory or cwd)
                end,
            },
        }, function(values)
            ---@cast values {directory: string, name: string}
            local id = assert(core.generate_random_id())
            registry.update(function(state)
                local root = assert(registry.resolve_project_root(state, values.directory, cwd, nil, file))
                state.projects[id] = {
                    name = values.name,
                    root = root,
                    profiles = vim.empty_dict(),
                    associations = vim.empty_dict(),
                }
            end)
            vim.notify("Registered " .. values.name)
            if on_registered then
                on_registered(id)
            end
        end)
    end,

    ---@param filename string?
    ---@param ancestor_directories? string[]
    ---@param validate_root fun(path: string, context: PropertyComposer.Context): boolean, string?
    ---@return PropertyComposer.StringElement
    create_root_property = function(filename, ancestor_directories, validate_root)
        return {
            type = "string",
            label = "Project root",
            required = true,
            constraints = { min_length = 1 },
            default = P.suggest_project_root(filename),
            editor = { type = "path", kind = "directory", allow_new = false },
            description = ancestor_directories and ("Ancestor directories: " .. table.concat(ancestor_directories, ", ")) or nil,
            validate = validate_root,
        }
    end,

    ---Suggest the nearest Git root, then the file directory, then the Neovim cwd.
    ---@param filename string?
    ---@return string
    suggest_project_root = function(filename)
        if filename then
            local info = vim.uv.fs_stat(filename)
            if info and info.type == "file" then
                local git_root = vim.fs.root(filename, ".git")
                if git_root then
                    return git_root
                end
                local resolved_file = assert(vim.uv.fs_realpath(filename))
                return assert(vim.fs.dirname(resolved_file))
            end
        end
        return vim.fn.getcwd()
    end,
}

return M
