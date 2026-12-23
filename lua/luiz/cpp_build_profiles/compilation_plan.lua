local filesystem = require("basis.filesystem")
local IS_WINDOWS = vim.fn.has("win32") == 1
local M, P

---@class CppBuildRunConfiguration
---@field program string
---@field cwd string
---@field args string[]
---@field env table<string, string>

---@class CppBuildCompilationPlan
M = {
    ---Render arguments relevant to parsing the project in the selected language.
    ---@param root string
    ---@param profile CppBuildProfile
    ---@return string[]
    render_semantic_arguments = function(root, profile)
        local args = { "-x", profile.language, "-std=" .. profile.standard }
        if profile.optimization then
            args[#args + 1] = "-O" .. profile.optimization
        end
        if profile.debug_symbols then
            args[#args + 1] = "-g"
        end
        if profile.architecture then
            args[#args + 1] = "-march=" .. profile.architecture
        end
        P.append_path_arguments(args, root, "-I", profile.include_directories)
        P.append_path_arguments(args, root, "-isystem", profile.system_include_directories)
        P.append_prefixed_arguments(args, "-D", profile.definitions)
        P.append_prefixed_arguments(args, "-U", profile.undefinitions)
        vim.list_extend(args, profile.warnings or {})
        if profile.sanitizers and #profile.sanitizers > 0 then
            args[#args + 1] = "-fsanitize=" .. table.concat(profile.sanitizers, ",")
        end
        vim.list_extend(args, profile.compiler_arguments or {})
        return args
    end,

    ---@param root string
    ---@param profile CppBuildProfile
    ---@return string[]
    render_build_arguments = function(root, profile)
        local arguments = { M.render_project_path(root, profile.compiler) }
        vim.list_extend(arguments, M.render_semantic_arguments(root, profile))
        vim.list_extend(arguments, P.resolve_source_files(root, profile.source_files))
        arguments[#arguments + 1] = "-x"
        arguments[#arguments + 1] = "none"
        arguments[#arguments + 1] = "-o"
        arguments[#arguments + 1] = M.render_project_path(root, profile.output_file)
        P.append_path_arguments(arguments, root, "-L", profile.library_directories)
        P.append_prefixed_arguments(arguments, "-l", profile.libraries)
        vim.list_extend(arguments, profile.linker_arguments or {})
        return arguments
    end,

    ---Render a path for a tool running from the project root, preserving project-relative paths.
    ---@param root string
    ---@param path string
    ---@return string
    render_project_path = function(root, path)
        if P.is_project_relative_path(path) then
            return path ~= "" and path or "."
        end
        return assert(filesystem.resolve_absolute_path(path, root))
    end,

    ---Resolve run paths independently of the build and process working directories.
    ---@param root string
    ---@param profile CppBuildProfile
    ---@return CppBuildRunConfiguration
    resolve_run_configuration = function(root, profile)
        local environment = vim.empty_dict()
        for _, assignment in ipairs(profile.run_environment or {}) do
            local name, value = assignment:match("^([%a_][%w_]*)=(.*)$")
            environment[name] = value
        end
        return {
            program = assert(filesystem.resolve_absolute_path(profile.output_file, root)),
            cwd = assert(filesystem.resolve_absolute_path(profile.run_directory or ".", root)),
            args = profile.run_arguments or {},
            env = environment,
        }
    end,
}

---@class CppBuildCompilationPlanPrivate
P = {
    append_prefixed_arguments = function(arguments, prefix, values)
        for _, value in ipairs(values or {}) do
            arguments[#arguments + 1] = prefix
            arguments[#arguments + 1] = value
        end
    end,

    append_path_arguments = function(arguments, root, prefix, paths)
        for _, path in ipairs(paths or {}) do
            arguments[#arguments + 1] = prefix
            arguments[#arguments + 1] = M.render_project_path(root, path)
        end
    end,

    ---@param path string
    ---@return boolean
    is_project_relative_path = function(path)
        if path == "~" or vim.startswith(path, "~/") or vim.startswith(path, "/") then
            return false
        end
        return not IS_WINDOWS
            or not (vim.startswith(path, "~\\") or vim.startswith(path, "\\") or path:match("^%a:"))
    end,

    resolve_source_files = function(root, patterns)
        local sources, seen = {}, {}
        local base = IS_WINDOWS and root:gsub("\\", "/") or root
        local prefix = vim.endswith(base, "/") and base or base .. "/"
        for _, pattern in ipairs(patterns) do
            local matches = assert(filesystem.expand_glob(pattern, root, { prefer_literal = true }))
            local project_relative = P.is_project_relative_path(pattern)
            local matched_file = false
            for _, match in ipairs(matches) do
                local entry = vim.uv.fs_stat(match)
                if entry and entry.type == "file" then
                    matched_file = true
                    local identity, issue = filesystem.canonicalize_path(match, root)
                    assert(identity, "Could not canonicalize source " .. match .. (issue and ": " .. issue or ""))
                    if not seen[identity] then
                        seen[identity] = true
                        -- Strip the base without collapsing dot segments across symlinks.
                        local source = project_relative and vim.startswith(match, prefix)
                            and match:sub(#prefix + 1) or match
                        sources[#sources + 1] = source:sub(1, 1) == "-" and "./" .. source or source
                    end
                end
            end
            assert(matched_file, "No source files match " .. pattern)
        end
        return sources
    end,
}
return M
