local filesystem = require("basis.filesystem")
local CPP_SOURCE_EXTENSIONS = { "C", "cc", "cp", "cpp", "CPP", "cxx", "c++", "C++", "cxxm", "cppm", "ixx", "mpp" }
local MAX_PATH_COMPONENT_BYTES = 255
local WINDOWS_DEVICE_NAMES = { CON = true, PRN = true, AUX = true, NUL = true }
local LATIN_ACCENTED_CHARACTERS = "ÀÁÂÃÄÅàáâãäåÇçÈÉÊËèéêëÌÍÎÏìíîïÑñÒÓÔÕÖØòóôõöøÙÚÛÜùúûüÝŸýÿ"
local LATIN_ASCII_EQUIVALENTS = "AAAAAAaaaaaaCcEEEEeeeeIIIIiiiiNnOOOOOOooooooUUUUuuuuYYyy"
local M, P

---@class CppBuildCompilationProfileCatalog
M = {
    ---@param filename string
    ---@param project CppBuildProject
    ---@param profile_name string
    ---@return PropertyComposer.ComposerDefinition
    create = function(filename, project, profile_name)
        local root = project.root
        local source = vim.fs.relpath(root, filename) or filename
        local c_source = filename:sub(-2) == ".c"
        local run_environment = P.create_list_property("Environment overrides (NAME=value)")
        run_environment.validate = P.validate_environment_assignments
        return {
            title = "C/C++ Build Profile",
            selector = {
                collections = { "general", "compiler", "linking", "execution" },
                initial_collection = "general",
            },
            collections = {
                {
                    id = "general",
                    label = "General",
                    hint = "g",
                    auto_suggestion = true,
                    items = { "language", "compiler", "standard", "source_files", "output_file" },
                },
                {
                    id = "compiler",
                    label = "Compiler",
                    hint = "c",
                    items = {
                        "optimization",
                        "debug_symbols",
                        "warnings",
                        "include_directories",
                        "system_include_directories",
                        "definitions",
                        "undefinitions",
                        "sanitizers",
                        "architecture",
                        "compiler_arguments",
                    },
                },
                {
                    id = "linking",
                    label = "Linking",
                    hint = "l",
                    items = { "library_directories", "libraries", "linker_arguments" },
                },
                {
                    id = "execution",
                    label = "Execution",
                    hint = "e",
                    items = { "run_arguments", "run_directory", "run_environment" },
                },
            },
            elements = {
                language = P.create_choice_property("Language", { "c", "c++" }, c_source and "c" or "c++"),
                compiler = {
                    type = "string",
                    label = "Compiler",
                    description = "Executable name on PATH or path relative to the project.",
                    required = true,
                    constraints = { min_length = 1 },
                    suggestions = function(context)
                        return P.is_c(context, c_source) and { "cc", "gcc", "clang" }
                            or { "c++", "g++", "clang++" }
                    end,
                    default = function(context)
                        return P.is_c(context, c_source) and "cc" or "c++"
                    end,
                },
                standard = {
                    type = "enum",
                    label = "Language standard",
                    required = true,
                    editor = { type = "single_select" },
                    default = function(context)
                        return P.is_c(context, c_source) and "c17" or "c++20"
                    end,
                    options = function(context)
                        return P.create_options(
                            P.is_c(context, c_source) and { "c99", "c11", "c17", "c23", "gnu17", "gnu23" }
                                or { "c++11", "c++14", "c++17", "c++20", "c++23", "gnu++20", "gnu++23" }
                        )
                    end,
                },
                source_files = {
                    type = "list",
                    item_type = "string",
                    label = "Source files and globs",
                    description = "Relative paths and globs are resolved at the project root.",
                    required = true,
                    constraints = { min_items = 1 },
                    default = { source },
                    suggestions = function(context)
                        local extension = "c"
                        if not P.is_c(context, c_source) then
                            local source_extension = filename:match("%.([^./\\]+)$")
                            extension = vim.tbl_contains(CPP_SOURCE_EXTENSIONS, source_extension) and source_extension or "cpp"
                        end
                        local suggestions = {}
                        for _, prefix in ipairs({ "*.", "src/*.", "**/*." }) do
                            local pattern = prefix .. extension
                            local matches = filesystem.expand_glob(pattern, root)
                            if matches and matches[1] then
                                suggestions[#suggestions + 1] = pattern
                            end
                        end
                        return suggestions
                    end,
                    editor = { type = "list", item_editor = { type = "text" } },
                },
                output_file = {
                    type = "string",
                    label = "Executable output",
                    required = true,
                    description = "Output filename relative to the project or an absolute path.",
                    constraints = { min_length = 1 },
                    default = P.create_default_output_path(project, profile_name),
                    editor = { type = "path", kind = "file", allow_new = true },
                },
                optimization = {
                    type = "enum",
                    label = "Optimization",
                    options = P.create_options({ "0", "1", "2", "3", "g", "s", "fast" }),
                    editor = { type = "single_select" },
                    default = "0",
                },
                debug_symbols = { type = "boolean", label = "Debug symbols (-g)", editor = { type = "toggle" }, default = false },
                warnings = P.create_list_property(
                    "Warnings and diagnostics",
                    { "-Wall", "-Wextra", "-Wpedantic", "-Werror", "-Wconversion" }
                ),
                include_directories = P.create_list_property("Include directories (-I)", { "include", "src" }, "directory"),
                system_include_directories = P.create_list_property("System include directories (-isystem)", nil, "directory"),
                definitions = P.create_list_property("Macro definitions (-D)", { "NDEBUG", "DEBUG=1" }),
                undefinitions = P.create_list_property("Macros to undefine (-U)"),
                sanitizers = {
                    type = "set",
                    item_type = "string",
                    label = "Sanitizers",
                    options = P.create_options({ "address", "undefined", "thread", "leak" }),
                    editor = { type = "multi_select" },
                },
                architecture = { type = "string", label = "Architecture (-march)", suggestions = { "native", "x86-64" } },
                compiler_arguments = P.create_list_property("Additional compiler arguments", { "-pthread", "-fno-omit-frame-pointer" }),
                library_directories = P.create_list_property("Library search directories (-L)", nil, "directory"),
                libraries = P.create_list_property("Libraries (-l)", { "m", "pthread", "dl" }),
                linker_arguments = P.create_list_property("Additional linker arguments", { "-pthread", "-Wl,--as-needed" }),
                run_arguments = P.create_list_property("Program arguments"),
                run_directory = {
                    type = "string",
                    label = "Run working directory",
                    default = ".",
                    editor = { type = "path", kind = "directory", allow_new = false },
                },
                run_environment = run_environment,
            },
        }
    end,
}

---@class CppBuildCompilationProfileCatalogPrivate
P = {
    ---@param name string
    ---@return string
    create_output_path_component = function(name)
        local translated = vim.fn.tr(name, LATIN_ACCENTED_CHARACTERS, LATIN_ASCII_EQUIVALENTS)
        local component = translated:gsub("[^A-Za-z0-9_. %-]+", "_"):gsub("^ +", ""):gsub("[. ]+$", "")
        local stem = vim.trim(component:match("^[^.]+") or ""):upper()
        if #component <= MAX_PATH_COMPONENT_BYTES
            and translated:find("[A-Za-z0-9_%-]")
            and not WINDOWS_DEVICE_NAMES[stem]
            and not stem:match("^COM%d$")
            and not stem:match("^LPT%d$")
        then
            return component
        end
        -- The prefix is reserved for generated components and excluded from readable names.
        return "~" .. vim.fn.sha256(name)
    end,

    ---@param project CppBuildProject
    ---@param profile_name string
    ---@return string
    create_default_output_path = function(project, profile_name)
        local occupied = {}
        for name, profile in pairs(project.profiles) do
            if name ~= profile_name then
                local absolute = filesystem.resolve_absolute_path(profile.output_file, project.root)
                if absolute then
                    occupied[vim.fn.tolower(vim.fs.normalize(absolute, { expand_env = false }))] = true
                end
            end
        end
        local directory = P.create_output_path_component(profile_name)
        local executable = P.create_output_path_component(project.name)
        local candidate = "build/" .. directory .. "/" .. executable
        local attempt = 0
        -- A renamed profile can still be using the default generated for its former name.
        while occupied[vim.fn.tolower(vim.fs.joinpath(project.root, candidate))] do
            attempt = attempt + 1
            local fallback_directory = "~" .. vim.fn.sha256(profile_name)
            if attempt > 1 then
                fallback_directory = fallback_directory .. "-" .. attempt
            end
            candidate = "build/" .. fallback_directory .. "/" .. executable
        end
        return candidate
    end,

    is_c = function(context, default_is_c)
        local language = context.document_property_values.language
        if language then
            return language == "c"
        end
        return default_is_c
    end,
    create_options = function(values)
        return vim.tbl_map(function(value)
            return { value = value, label = value }
        end, values)
    end,
    create_choice_property = function(label, values, default)
        return {
            type = "enum",
            label = label,
            required = true,
            default = default,
            options = P.create_options(values),
            editor = { type = "single_select" },
        }
    end,
    create_list_property = function(label, suggestions, path_kind)
        return {
            type = "list",
            item_type = "string",
            label = label,
            suggestions = suggestions,
            description = "Enter each value as a separate argument.",
            editor = {
                type = "list",
                item_editor = path_kind and { type = "path", kind = path_kind, allow_new = false } or { type = "text" },
            },
        }
    end,

    validate_environment_assignments = function(values)
        for _, entry in ipairs(values) do
            if not entry:match("^[%a_][%w_]*=") then
                return false, "Expected NAME=value: " .. entry
            end
        end
        return true
    end,
}

return M
