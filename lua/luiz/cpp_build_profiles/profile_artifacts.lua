local core = require("basis.core")
local filesystem = require("basis.filesystem")
local editor = require("basis.nvim")
local plan = require("luiz.cpp_build_profiles.compilation_plan")

local INVALID_COMPILE_FLAGS_ARGUMENT = "Argument cannot be represented in compile_flags.txt: %s"
local SHELL_SCRIPT_DIRECTORY = '"$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"'
local SHELL_SCRIPT_TEMPLATE = [[
#!/bin/sh
set -e
cd -- {{project_root}}
mkdir -p -- {{output_directory}}
{{build_command}}
if [ "${1-}" = --run ]; then
    set -- {{run_command}}
    CDPATH= cd -- {{run_directory}}
    exec {{run_environment}}"$@"
fi
]]
local BATCH_SCRIPT_TEMPLATE = ([[
@echo off
setlocal DisableDelayedExpansion
cd /d "%~dp0."
if errorlevel 1 exit /b 1
cd /d {{project_root}}
if errorlevel 1 exit /b 1
if not exist {{output_directory}} mkdir {{output_directory}}
if errorlevel 1 exit /b 1
{{build_command}}
if errorlevel 1 exit /b %errorlevel%
if not "%~1"=="--run" exit /b 0
cd /d {{run_directory}}
if errorlevel 1 exit /b 1
{{run_environment}}{{run_command}}
exit /b
]]):gsub("\n", "\r\n")

local uv = vim.uv
local M, P

---@class CppBuildProfileArtifacts
M = {
    ---@param project CppBuildProject
    ---@param profile CppBuildProfile
    generate_clangd_flags = function(project, profile)
        local arguments = plan.render_semantic_arguments(project.root, profile)
        for _, argument in ipairs(arguments) do
            assert(
                not argument:find("[\r\n]") and vim.trim(argument) == argument,
                INVALID_COMPILE_FLAGS_ARGUMENT:format(vim.inspect(argument))
            )
        end
        local path = vim.fs.joinpath(project.root, "compile_flags.txt")
        if P.write_file_with_overwrite_confirmation(path, table.concat(arguments, "\n") .. "\n") then
            for _, client in ipairs(vim.lsp.get_clients({ name = "clangd" })) do
                if client.root_dir and uv.fs_realpath(client.root_dir) == project.root then
                    editor.restart_lsp_client(client, function(_, issue)
                        if issue then vim.notify(issue, vim.log.levels.WARN) end
                    end)
                end
            end
            return true
        end
        return false
    end,

    is_supported_script_path = function(path)
        local extension = path:match("%.(%a+)$")
        return extension == "sh" or extension == "cmd" or extension == "bat"
    end,

    ---@param project CppBuildProject
    ---@param profile CppBuildProfile
    ---@param destination string
    export_script = function(project, profile, destination)
        local path = assert(filesystem.resolve_absolute_path(destination, project.root))
        assert(M.is_supported_script_path(path), "Use a .sh, .cmd or .bat destination")
        local parent = assert(uv.fs_realpath(vim.fs.dirname(path)), "Script parent directory does not exist")
        path = vim.fs.joinpath(parent, vim.fs.basename(path))
        local build = plan.render_build_arguments(project.root, profile)
        local relative_root, issue = filesystem.get_relative_path(parent, project.root)
        assert(not issue, issue)
        local root_path = relative_root or project.root
        local output_file = plan.render_project_path(project.root, profile.output_file)
        local run_directory = plan.render_project_path(project.root, profile.run_directory or ".")
        local shell = path:sub(-3) == ".sh"
        local script = shell and P.render_shell_script(profile, build, root_path, output_file, run_directory)
            or P.render_batch_script(profile, build, root_path, output_file, run_directory)
        if P.write_file_with_overwrite_confirmation(path, script, shell) then
            vim.notify("Exported build script: " .. path)
        end
    end,
}

---@class CppBuildProfileArtifactsPrivate
P = {
    ---@param template string
    ---@param values table<string, string>
    ---@return string
    fill_script_template = function(template, values)
        local script = template:gsub("{{([%w_]+)}}", function(name)
            return assert(values[name], "Unknown script placeholder: " .. name)
        end)
        return script
    end,

    write_file_with_overwrite_confirmation = function(path, content, executable)
        local stat, issue = filesystem.get_path_info(path, vim.fs.dirname(path), false)
        assert(not issue, issue)
        if stat then
            assert(stat.type == "file" or stat.type == "link", "Cannot replace " .. path)
            if vim.fn.confirm("Replace " .. path .. "?", "&Yes\n&No", 2) ~= 1 then
                vim.notify("Kept existing file: " .. path)
                return false
            end
        end
        local options = { mode = executable and 493 or 420 }
        if stat then
            assert(filesystem.replace_file_atomically(path, content, options))
        else
            assert(filesystem.create_file_exclusively(path, content, options))
        end
        return true
    end,

    ---@param profile CppBuildProfile
    ---@param build string[]
    ---@param root_path string
    ---@param output_file string
    ---@param run_directory string
    render_shell_script = function(profile, build, root_path, output_file, run_directory)
        local command_arguments = vim.tbl_map(function(value)
            return assert(core.quote_posix_shell_argument(value))
        end, build)
        local quoted_root = assert(core.quote_posix_shell_argument(root_path))
        if root_path:sub(1, 1) ~= "/" then
            quoted_root = SHELL_SCRIPT_DIRECTORY .. "/" .. quoted_root
        end
        local program = assert(core.quote_posix_shell_argument(output_file))
        if output_file:sub(1, 1) ~= "/" then
            -- The template expands this path before changing to the run directory.
            program = '"$PWD"/' .. program
        end
        local arguments = vim.tbl_map(function(value)
            return assert(core.quote_posix_shell_argument(value))
        end, profile.run_arguments or {})
        local environment = vim.tbl_map(function(value)
            return assert(core.quote_posix_shell_argument(value))
        end, profile.run_environment or {})
        return P.fill_script_template(SHELL_SCRIPT_TEMPLATE, {
            project_root = quoted_root,
            output_directory = assert(core.quote_posix_shell_argument(vim.fs.dirname(output_file))),
            build_command = table.concat(command_arguments, " "),
            run_directory = assert(core.quote_posix_shell_argument(run_directory)),
            run_environment = #environment > 0 and ("env " .. table.concat(environment, " ") .. " ") or "",
            run_command = program .. (#arguments > 0 and (" " .. table.concat(arguments, " ")) or ""),
        })
    end,

    ---@param profile CppBuildProfile
    ---@param build string[]
    ---@param root_path string
    ---@param output_file string
    ---@param run_directory string
    render_batch_script = function(profile, build, root_path, output_file, run_directory)
        local function convert_to_windows_path(path)
            return (path:gsub("/", "\\"))
        end
        local output_parent = assert(core.quote_batch_argument(convert_to_windows_path(vim.fs.dirname(output_file))))
        local working_directory = assert(core.quote_batch_argument(convert_to_windows_path(run_directory)))
        local windows_root = convert_to_windows_path(root_path)
        local arguments = vim.tbl_map(function(value)
            return assert(core.quote_batch_argument(value))
        end, vim.list_slice(build, 2))
        local environment = {}
        for _, entry in ipairs(profile.run_environment or {}) do
            assert(not entry:find("[\r\n]"), "Batch environment values cannot contain line breaks")
            environment[#environment + 1] = "set " .. entry:gsub("%%", "%%%%"):gsub('[%^&|<>()"]', "^%0") .. "\r\n"
        end
        local windows_output = convert_to_windows_path(output_file)
        local executable = assert(core.quote_batch_argument(windows_output))
        if not windows_output:match("^\\") and not windows_output:match("^%a:\\") then
            executable = assert(core.quote_batch_argument(windows_root .. "\\" .. windows_output))
            if not windows_root:match("^\\") and not windows_root:match("^%a:\\") then
                executable = '"%~dp0' .. executable:sub(2)
            end
        end
        local args = vim.tbl_map(function(value)
            return assert(core.quote_batch_argument(value))
        end, profile.run_arguments or {})
        local compiler = assert(core.quote_batch_argument(convert_to_windows_path(build[1])))
        return P.fill_script_template(BATCH_SCRIPT_TEMPLATE, {
            project_root = assert(core.quote_batch_argument(windows_root)),
            output_directory = output_parent,
            build_command = compiler .. " " .. table.concat(arguments, " "),
            run_directory = working_directory,
            run_environment = table.concat(environment),
            run_command = executable .. (#args > 0 and (" " .. table.concat(args, " ")) or ""),
        })
    end,
}

return M
