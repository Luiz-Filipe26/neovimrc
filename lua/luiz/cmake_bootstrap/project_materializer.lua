local project_path_resolver = require("luiz.cmake_bootstrap.project_path_resolver")
local project_template_renderer = require("luiz.cmake_bootstrap.project_template_renderer")

local uv = vim.uv
local DIRECTORY_MODE = tonumber("755", 8)
local FILE_MODE = tonumber("644", 8)

---@class CMakeBootstrap.Inputs
---@field directory_name string
---@field project_name string
---@field target_name string
---@field parent_directory string
---@field language "C"|"CXX"
---@field project_type "executable"|"static_library"|"shared_library"
---@field standard "C17"|"C23"|"C++20"|"C++23"
---@field generator "Ninja"|"Unix Makefiles"
---@field c_compiler? string
---@field cxx_compiler? string

---@class CMakeBootstrap.CreatedProject
---@field directory string
---@field preset "dev"|"dev-local"

local M, P

---@class CMakeBootstrapProjectMaterializer
M = {
    ---Create the project in a new directory using values validated by the composition.
    ---@param inputs CMakeBootstrap.Inputs
    ---@param cwd string
    ---@return CMakeBootstrap.CreatedProject? project
    ---@return string? issue Always present when project creation fails.
    create = function(inputs, cwd)
        local directory, issue = project_path_resolver.resolve_project_directory(
            inputs.directory_name, inputs.parent_directory, cwd
        )
        if not directory then return nil, assert(issue) end

        local compiler
        local compiler_field = inputs.language == "C" and "c_compiler" or "cxx_compiler"
        local compiler_value = inputs[compiler_field]
        if compiler_value then
            compiler, issue = project_path_resolver.resolve_compiler(compiler_value, cwd)
            if not compiler then return nil, assert(issue) end
        end

        local files, subdirectories = project_template_renderer.render(inputs, compiler)
        local created, mkdir_issue, code = uv.fs_mkdir(directory, DIRECTORY_MODE)
        if not created then
            if code == "EEXIST" then
                return nil, "Project destination already exists: " .. directory
            end
            return nil, ("Could not create project directory %s: %s"):format(directory, mkdir_issue)
        end

        local created_directories = { directory }
        local created_files = {}
        local ok, write_issue = pcall(P.write_project_tree, directory, subdirectories, files, created_directories, created_files)
        if not ok then
            local cleanup_issue = P.remove_created_paths(created_files, created_directories)
            local message = ("Could not create project at %s: %s"):format(directory, write_issue)
            if cleanup_issue then
                message = message .. "\nCould not remove all generated paths: " .. cleanup_issue
            end
            return nil, message
        end

        return { directory = directory, preset = compiler and "dev-local" or "dev" }
    end,
}

---@class CMakeBootstrapProjectMaterializerPrivate
P = {
    ---@param directory string
    ---@param subdirectories string[]
    ---@param files {path: string, content: string}[]
    ---@param created_directories string[] Updated with directories created by this call.
    ---@param created_files string[] Updated with files created by this call.
    write_project_tree = function(directory, subdirectories, files, created_directories, created_files)
        for _, relative in ipairs(subdirectories) do
            local path = vim.fs.joinpath(directory, relative)
            assert(uv.fs_mkdir(path, DIRECTORY_MODE))
            created_directories[#created_directories + 1] = path
        end
        for _, file in ipairs(files) do
            local path = vim.fs.joinpath(directory, file.path)
            local fd = assert(uv.fs_open(path, "wx", FILE_MODE))
            created_files[#created_files + 1] = path
            local count, write_issue = uv.fs_write(fd, file.content, 0)
            local closed, close_issue = uv.fs_close(fd)
            assert(count == #file.content, write_issue or ("Incomplete write to " .. path))
            assert(closed, close_issue)
        end
    end,

    ---@param files string[]
    ---@param directories string[]
    ---@return string? first_issue
    remove_created_paths = function(files, directories)
        local first_issue
        for index = #files, 1, -1 do
            local _, issue = uv.fs_unlink(files[index])
            first_issue = first_issue or issue
        end
        for index = #directories, 1, -1 do
            local _, issue = uv.fs_rmdir(directories[index])
            first_issue = first_issue or issue
        end
        return first_issue
    end,
}

return M
