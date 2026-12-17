local project_path_resolver = require("luiz.cmake_bootstrap.project_path_resolver")

local TARGET_NAME_PATTERN = "^[A-Za-z0-9_.+%-]+$"
local RESERVED_TARGET_NAMES = {
    all = true, ALL_BUILD = true, help = true, install = true, INSTALL = true,
    preinstall = true, clean = true, edit_cache = true, rebuild_cache = true, ZERO_CHECK = true,
}
local CMAKE_BUILD_FILES = {
    CMakeFiles = true,
    ["CMakeCache.txt"] = true,
    ["cmake_install.cmake"] = true,
    ["compile_commands.json"] = true,
}
local NINJA_BUILD_FILES = { ["build.ninja"] = true, [".ninja_deps"] = true, [".ninja_log"] = true }

local M, P

---@class CMakeBootstrapProjectPropertyCatalog
M = {
    ---Describe the properties and guided order for a new project.
    ---@return PropertyComposer.ComposerDefinition
    create_definition = function()
        return {
            title = "Create C/C++ Project",
            selector = { collections = { "general", "toolchain" }, initial_collection = "general" },
            collections = {
                {
                    id = "general",
                    label = "General",
                    hint = "g",
                    auto_suggestion = true,
                    items = {
                        "directory_name", "parent_directory", "project_name",
                        "language", "project_type", "standard", "generator", "target_name",
                    },
                },
                { id = "toolchain", label = "Toolchain", hint = "t", items = { "c_compiler", "cxx_compiler" } },
            },
            elements = {
                directory_name = {
                    type = "string",
                    label = "Directory name",
                    description = "Name of the new directory inside the parent directory. Spaces are allowed.",
                    required = true,
                    validate = P.validate_directory_name,
                },
                parent_directory = {
                    type = "string",
                    label = "Parent directory",
                    description = "An existing directory under which the new project will be created.",
                    required = true,
                    default = function(context) return context.environment.cwd end,
                    constraints = { min_length = 1 },
                    editor = { type = "path", kind = "directory", allow_new = false },
                    validate = function(value, context)
                        local path, issue = project_path_resolver.resolve_parent_directory(value, context.environment.cwd)
                        return path ~= nil, issue
                    end,
                },
                project_name = {
                    type = "string",
                    label = "Project name",
                    description = "Name declared by CMake project(). Spaces are allowed.",
                    required = true,
                    default = function(context)
                        local directory_name = context.document_property_values.directory_name
                        if type(directory_name) == "string" and P.validate_project_name(directory_name) then
                            return directory_name
                        end
                    end,
                    validate = P.validate_project_name,
                },
                target_name = {
                    type = "string",
                    label = "Target name",
                    description = "Name of the initial CMake build target.",
                    required = true,
                    default = function(context)
                        local values = context.document_property_values
                        return P.suggest_target_name(values.project_name, values.project_type, values.generator)
                    end,
                    validate = function(value, context)
                        local values = context.document_property_values
                        return P.validate_target_name(value, values.project_type, values.generator)
                    end,
                },
                language = {
                    type = "enum",
                    label = "Language",
                    required = true,
                    default = "CXX",
                    options = {
                        { value = "C", label = "C" },
                        { value = "CXX", label = "C++" },
                    },
                    editor = { type = "single_select" },
                },
                project_type = {
                    type = "enum",
                    label = "Project type",
                    required = true,
                    default = "executable",
                    options = {
                        { value = "executable", label = "Executable" },
                        { value = "static_library", label = "Static library" },
                        { value = "shared_library", label = "Shared library" },
                    },
                    editor = { type = "single_select" },
                },
                standard = {
                    type = "enum",
                    label = "Language standard",
                    required = true,
                    default = function(context)
                        return P.get_selected_language(context) == "C" and "C17" or "C++20"
                    end,
                    options = function(context)
                        if P.get_selected_language(context) == "C" then
                            return {
                                { value = "C17", label = "C17" },
                                { value = "C23", label = "C23", description = "Requires a compatible toolchain." },
                            }
                        end
                        return {
                            { value = "C++20", label = "C++20" },
                            { value = "C++23", label = "C++23", description = "Requires a compatible toolchain." },
                        }
                    end,
                    editor = { type = "single_select" },
                },
                generator = {
                    type = "enum",
                    label = "Generator",
                    required = true,
                    default = "Ninja",
                    options = {
                        { value = "Ninja", label = "Ninja" },
                        { value = "Unix Makefiles", label = "Unix Makefiles" },
                    },
                    editor = { type = "single_select" },
                    validate = function(value)
                        local executable = value == "Ninja" and "ninja" or "make"
                        return vim.fn.executable(executable) == 1,
                            ("Generator %s requires %s on PATH"):format(value, executable)
                    end,
                },
                c_compiler = P.define_compiler_property("C", "C compiler"),
                cxx_compiler = P.define_compiler_property("CXX", "C++ compiler"),
            },
        }
    end,
}

---@class CMakeBootstrapProjectPropertyCatalogPrivate
P = {
    ---@param context PropertyComposer.Context
    ---@return PropertyComposer.Value
    get_selected_language = function(context)
        return context.document_property_values.language or "CXX"
    end,

    ---@param language string
    ---@param label string
    ---@return PropertyComposer.StringElement
    define_compiler_property = function(language, label)
        return {
            type = "string",
            label = label,
            description = "Optional. An explicit compiler is recorded in the personal dev-local preset.",
            available = function(context) return P.get_selected_language(context) == language end,
            constraints = { min_length = 1 },
            editor = { type = "path", kind = "file", allow_new = false },
            validate = function(value, context)
                local path, issue = project_path_resolver.resolve_compiler(value, context.environment.cwd)
                return path ~= nil, issue
            end,
        }
    end,

    ---@param name string
    ---@param context PropertyComposer.Context
    ---@return boolean
    ---@return string?
    validate_directory_name = function(name, context)
        if name == "" or name == "." or name == ".." or name:find("[/%z]") then
            return false, "Expected a single new directory name"
        end
        local parent_directory = context.document_property_values.parent_directory
        if type(parent_directory) == "string" and parent_directory ~= "" then
            -- The parent property owns diagnostics for an invalid parent path.
            local destination = project_path_resolver.resolve_project_directory(
                name, parent_directory, context.environment.cwd
            )
            if destination and vim.uv.fs_lstat(destination) then
                return false, "Project destination already exists: " .. destination
            end
        end
        return true
    end,

    ---@param name string
    ---@return boolean
    ---@return string?
    validate_project_name = function(name)
        if name == "" then return false, "Expected a project name" end
        -- Keep the name representable on one line in the CMake cache.
        if name:find("[%z\r\n]") then
            return false, "Project names cannot contain NUL or a line break"
        end
        return true
    end,

    ---@param name string
    ---@param project_type PropertyComposer.Value?
    ---@param generator PropertyComposer.Value?
    ---@return boolean
    ---@return string?
    validate_target_name = function(name, project_type, generator)
        if not name:match(TARGET_NAME_PATTERN) then
            return false, "Use only ASCII letters, digits, underscore, dot, plus or hyphen"
        end
        if RESERVED_TARGET_NAMES[name] or (generator == "Unix Makefiles" and name == "depend") then
            return false, "Reserved CMake target name: " .. name
        end
        -- Ninja also emits a build rule for the logical target name of a library.
        local conflicts_with_ninja = generator == "Ninja"
            and (name == "CMakeCache.txt" or name == "build.ninja")
        if name == "." or name == ".." or conflicts_with_ninja or (project_type == "executable"
            and (CMAKE_BUILD_FILES[name]
                or (generator == "Ninja" and NINJA_BUILD_FILES[name])
                or (generator == "Unix Makefiles" and name == "Makefile")))
        then
            return false, "Target name conflicts with a generated build path: " .. name
        end
        return true
    end,

    ---@param project_name PropertyComposer.Value?
    ---@param project_type PropertyComposer.Value?
    ---@param generator PropertyComposer.Value?
    ---@return string?
    suggest_target_name = function(project_name, project_type, generator)
        if type(project_name) ~= "string" then return end
        local candidate = project_name
        if not candidate:match(TARGET_NAME_PATTERN) then
            candidate = project_name:gsub("[^A-Za-z0-9_.+%-]+", "-"):gsub("^%-+", ""):gsub("%-+$", "")
            if candidate == "" then return end
        end
        if not P.validate_target_name(candidate, project_type, generator) then
            return candidate .. "_project"
        end
        return candidate
    end,
}

return M
