local property_composer = require("property_composer")
local project_property_catalog = require("luiz.cmake_bootstrap.project_property_catalog")
local project_materializer = require("luiz.cmake_bootstrap.project_materializer")

local M, P

---@class CMakeBootstrap
M = {
    ---Register the command that starts the project composition.
    setup = function()
        vim.api.nvim_create_user_command("CMakeNewProject", P.open_project_composition, {
            desc = "Create a C or C++ project with CMake",
        })
    end,
}

---@class CMakeBootstrapPrivate
P = {
    open_project_composition = function()
        local cwd = vim.fn.getcwd()
        property_composer.open_property_composer({
            definition = project_property_catalog.create_definition(),
            environment = { cwd = cwd },
            on_confirm = function(values)
                ---@cast values CMakeBootstrap.Inputs
                local result, issue = project_materializer.create(values, cwd)
                if not result then
                    vim.notify(assert(issue), vim.log.levels.ERROR, { title = "CMake Bootstrap" })
                    return
                end
                vim.notify(("Created CMake project at %s\nConfigure and build preset: %s"):format(
                    result.directory, result.preset
                ), vim.log.levels.INFO, { title = "CMake Bootstrap" })
            end,
        })
    end,
}

return M
