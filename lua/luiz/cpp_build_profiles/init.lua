local dialogs = require("luiz.cpp_build_profiles.composer_dialogs")
local profiles = require("luiz.cpp_build_profiles.profile_compositions")
local execution = require("luiz.cpp_build_profiles.profile_execution")
local projects = require("luiz.cpp_build_profiles.project_compositions")

local M, P

---@class CppBuildProfiles
M = {
    setup = function()
        P.register_commands()
    end,
}

---@class CppBuildProfilesPrivate
P = {
    register_commands = function()
        local commands = {
            CppRegisterProject = projects.register_current_project,
            CppRelocateProject = projects.relocate_project,
            CppProfile = function(args)
                projects.with_project(function(id, file)
                    profiles.edit_profile(id, file, args.args)
                end)
            end,
            CppDuplicateProfile = function()
                projects.with_project(function(id)
                    profiles.manage_profile(id, "Duplicate")
                end)
            end,
            CppRenameProfile = function()
                projects.with_project(function(id)
                    profiles.manage_profile(id, "Rename")
                end)
            end,
            CppDeleteProfile = function()
                projects.with_project(function(id)
                    profiles.manage_profile(id, "Delete")
                end)
            end,
            CppProfileAssociations = function()
                projects.with_project(profiles.manage_associations)
            end,
            CppGenerate = function()
                projects.with_project(profiles.generate_clangd_flags)
            end,
            CppExportProfile = function()
                projects.with_project(profiles.export_profile)
            end,
        }
        for _, operation in ipairs(execution.operation_names) do
            commands["Cpp" .. operation] = function()
                projects.with_project(function(id)
                    profiles.execute_operation(id, operation)
                end)
            end
        end
        for name, action in pairs(commands) do
            local options = { desc = "C/C++ build profiles" }
            if name == "CppProfile" then
                options.nargs = "+"
                options.complete = profiles.complete_profiles
            end
            vim.api.nvim_create_user_command(name, dialogs.wrap_with_error_notification(action), options)
        end
    end,
}

return M
