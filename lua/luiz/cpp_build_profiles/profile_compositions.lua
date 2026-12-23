local catalog = require("luiz.cpp_build_profiles.compilation_profile_catalog")
local dialogs = require("luiz.cpp_build_profiles.composer_dialogs")
local artifacts = require("luiz.cpp_build_profiles.profile_artifacts")
local execution = require("luiz.cpp_build_profiles.profile_execution")
local registry = require("luiz.cpp_build_profiles.project_registry")

local M, P

---@class CppBuildProfileCompositions
M = {
    ---@param prefix string
    ---@return string[]
    complete_profiles = function(prefix)
        local state = registry.load()
        local id = registry.find_project_for_file(state, vim.api.nvim_buf_get_name(0))
        if not id then
            return {}
        end
        local names = vim.tbl_keys(state.projects[id].profiles)
        table.sort(names)
        return vim.tbl_filter(function(name)
            return vim.startswith(name, prefix)
        end, names)
    end,

    ---@param id string
    ---@param file string
    ---@param name string
    edit_profile = function(id, file, name)
        assert(P.validate_profile_name(name))
        local project = assert(registry.load().projects[id])
        dialogs.open({
            definition = catalog.create(file, project, name),
            initial_values = project.profiles[name],
            environment = { cwd = project.root },
            on_confirm = function(values)
                ---@cast values CppBuildProfile
                local updated = registry.update(function(state)
                    local current = assert(state.projects[id], "Project no longer exists")
                    current.profiles[name] = values
                    return current
                end)
                vim.notify("Saved profile " .. name)
                if updated.associations.clangd == name then
                    artifacts.generate_clangd_flags(updated, values)
                end
            end,
        })
    end,

    ---@param id string
    ---@param operation "Duplicate"|"Rename"|"Delete"
    manage_profile = function(id, operation)
        local project = assert(registry.load().projects[id])
        local elements = { a_profile = P.create_profile_property(project, "Profile", true) }
        if operation ~= "Delete" then
            elements.b_name = {
                type = "string",
                label = "New name",
                required = true,
                constraints = { min_length = 1 },
                validate = function(name)
                    local valid, issue = P.validate_profile_name(name)
                    if not valid then
                        return false, issue
                    end
                    return not project.profiles[name], "A profile already has this name"
                end,
            }
        end
        dialogs.open_compact_composer(operation .. " C/C++ Profile", project.root, elements, function(values)
            ---@cast values {a_profile: string, b_name: string?}
            if
                operation == "Delete"
                and vim.fn.confirm("Delete profile " .. values.a_profile .. "?", "&Yes\n&No", 2) ~= 1
            then
                vim.notify("Kept profile " .. values.a_profile)
                return
            end
            registry.update(function(state)
                local current = assert(state.projects[id])
                local profile = assert(current.profiles[values.a_profile], "Profile no longer exists")
                if operation ~= "Delete" then
                    ---@cast values {a_profile: string, b_name: string}
                    assert(P.validate_profile_name(values.b_name))
                    assert(not current.profiles[values.b_name], "A profile already has this name")
                    current.profiles[values.b_name] = profile
                end
                if operation ~= "Duplicate" then
                    current.profiles[values.a_profile] = nil
                    for action, name in pairs(current.associations) do
                        if name == values.a_profile then
                            current.associations[action] = values.b_name
                        end
                    end
                end
            end)
            vim.notify(operation .. " completed")
        end)
    end,

    ---@param id string
    manage_associations = function(id)
        local project = assert(registry.load().projects[id])
        local elements, values = {}, {}
        for _, operation in ipairs(execution.operation_names) do
            elements[operation] = P.create_profile_property(project, operation, false)
            values[operation] = project.associations[operation]
        end
        dialogs.open_compact_composer("C/C++ Operation Profiles", project.root, elements, function(confirmed)
            ---@cast confirmed table<CppBuildOperation, string?>
            registry.update(function(state)
                local current = assert(state.projects[id])
                for _, operation in ipairs(execution.operation_names) do
                    local name = confirmed[operation]
                    assert(not name or current.profiles[name], "Profile no longer exists")
                    current.associations[operation] = name
                end
            end)
            vim.notify("Saved operation associations")
        end, values)
    end,

    ---@param id string
    ---@param operation CppBuildOperation
    execute_operation = function(id, operation)
        local project = assert(registry.load().projects[id])
        local profile = project.profiles[project.associations[operation]]
        if profile then
            execution.execute(project, profile, operation)
            return
        end
        dialogs.open_compact_composer("Choose Profile for " .. operation, project.root, {
            profile = P.create_profile_property(project, operation, true),
        }, function(values)
            ---@cast values {profile: string}
            registry.update(function(state)
                local current = assert(state.projects[id])
                assert(current.profiles[values.profile], "Profile no longer exists")
                current.associations[operation] = values.profile
            end)
            M.execute_operation(id, operation)
        end)
    end,

    ---@param id string
    generate_clangd_flags = function(id)
        local project = assert(registry.load().projects[id])
        dialogs.open_compact_composer("Generate Clangd Flags", project.root, {
            profile = P.create_profile_property(project, "Clangd profile", true),
        }, function(values)
            ---@cast values {profile: string}
            local current = assert(registry.load().projects[id])
            local profile = assert(current.profiles[values.profile], "Profile no longer exists")
            if artifacts.generate_clangd_flags(current, profile) then
                registry.update(function(state)
                    local latest = assert(state.projects[id])
                    assert(latest.profiles[values.profile], "Profile no longer exists")
                    latest.associations.clangd = values.profile
                end)
                vim.notify("Generated compile_flags.txt for " .. values.profile)
            end
        end, { profile = project.associations.clangd })
    end,

    ---@param id string
    export_profile = function(id)
        local project = assert(registry.load().projects[id])
        dialogs.open_compact_composer("Export Build Script", project.root, {
            a_profile = P.create_profile_property(project, "Profile", true),
            b_destination = {
                type = "string",
                label = "Script destination",
                required = true,
                default = "build.sh",
                editor = { type = "path", kind = "file", allow_new = true },
                validate = function(path)
                    return artifacts.is_supported_script_path(path), "Use a .sh, .cmd or .bat destination"
                end,
            },
        }, function(values)
            ---@cast values {a_profile: string, b_destination: string}
            local current = assert(registry.load().projects[id])
            artifacts.export_script(
                current,
                assert(current.profiles[values.a_profile], "Profile no longer exists"),
                values.b_destination
            )
        end)
    end,
}

---@class CppBuildProfileCompositionsPrivate
P = {
    ---@param name string
    ---@return boolean valid
    ---@return string? error
    validate_profile_name = function(name)
        if vim.trim(name) == "" then
            return false, "Enter a profile name"
        end
        return true
    end,

    ---@param project CppBuildProject
    ---@param label string
    ---@param required boolean
    ---@return PropertyComposer.EnumElement
    create_profile_property = function(project, label, required)
        local names = vim.tbl_keys(project.profiles)
        assert(#names > 0, "Create a profile with :CppProfile {name} first")
        table.sort(names)
        return {
            type = "enum",
            label = label,
            required = required,
            editor = { type = "single_select" },
            options = vim.tbl_map(function(name)
                return { value = name, label = name }
            end, names),
        }
    end,
}

return M
