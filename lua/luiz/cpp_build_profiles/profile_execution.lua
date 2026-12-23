local filesystem = require("basis.filesystem")
local editor = require("basis.nvim")
local plan = require("luiz.cpp_build_profiles.compilation_plan")
local M, P

---@alias CppBuildOperation "Build"|"Run"|"BuildAndRun"|"Debug"|"BuildAndDebug"

---@class CppBuildProfileExecution
M = {
    ---@type CppBuildOperation[]
    operation_names = { "Build", "Run", "BuildAndRun", "Debug", "BuildAndDebug" },

    ---@param project CppBuildProject
    ---@param profile CppBuildProfile
    ---@param operation CppBuildOperation
    execute = function(project, profile, operation)
        if operation == "Run" or operation == "Debug" then
            ---@cast operation "Run"|"Debug"
            P.launch_program(project, profile, operation)
            return
        end
        local argv = plan.render_build_arguments(project.root, profile)
        local output_directory = vim.fs.dirname(assert(filesystem.resolve_absolute_path(profile.output_file, project.root)))
        if vim.fn.isdirectory(output_directory) ~= 1 then
            local created, issue = pcall(vim.fn.mkdir, output_directory, "p")
            assert(
                vim.fn.isdirectory(output_directory) == 1,
                "Could not create output directory: " .. output_directory .. (created and "" or "\n" .. tostring(issue))
            )
        end
        vim.system(
            argv,
            { cwd = project.root, text = true },
            vim.schedule_wrap(function(result)
                local diagnostics = result.stdout or ""
                if result.stderr and result.stderr ~= "" then
                    if diagnostics ~= "" and diagnostics:sub(-1) ~= "\n" and result.stderr:sub(1, 1) ~= "\n" then
                        diagnostics = diagnostics .. "\n"
                    end
                    diagnostics = diagnostics .. result.stderr
                end
                local updated, quickfix_issue = pcall(P.update_build_quickfix, project, diagnostics, result.code ~= 0)
                if not updated then
                    vim.notify("Could not update build quickfix: " .. tostring(quickfix_issue), vim.log.levels.ERROR)
                end
                if result.code ~= 0 then
                    vim.notify(("Build failed (exit %d)\n%s"):format(result.code, diagnostics), vim.log.levels.ERROR)
                    return
                end
                vim.notify("Built " .. profile.output_file)
                if operation == "Build" then
                    return
                end
                local launch_operation = operation == "BuildAndDebug" and "Debug" or "Run"
                local ok, launch_issue = pcall(P.launch_program, project, profile, launch_operation)
                if not ok then
                    vim.notify(tostring(launch_issue), vim.log.levels.ERROR)
                end
            end)
        )
    end,
}

---@class CppBuildProfileExecutionPrivate
P = {
    ---@param project CppBuildProject
    ---@param diagnostics string
    ---@param open_on_failure boolean
    update_build_quickfix = function(project, diagnostics, open_on_failure)
        local lines = vim.split(diagnostics, "\n", { trimempty = true })
        local parsed, items, issue = pcall(editor.parse_quickfix_lines, lines, project.root)
        assert(vim.fn.setqflist({}, " ", {
            title = project.name .. " · C/C++ Build",
            items = (parsed and items) or {},
        }) == 0, "Could not publish quickfix list")
        assert(parsed, items)
        assert(items, issue)
        if open_on_failure and #items > 0 then
            vim.cmd.copen()
        end
    end,

    ---@param project CppBuildProject
    ---@param profile CppBuildProfile
    ---@param operation "Run"|"Debug"
    launch_program = function(project, profile, operation)
        local run = plan.resolve_run_configuration(project.root, profile)
        assert(vim.fn.executable(run.program) == 1, "Executable does not exist or is not executable: " .. run.program)
        assert(vim.fn.isdirectory(run.cwd) == 1, "Run directory does not exist: " .. run.cwd)
        if operation == "Debug" then
            local dap = require("dap")
            if not dap.adapters.codelldb then
                local adapter = vim.fn.exepath("codelldb")
                if adapter == "" then
                    adapter = vim.fs.joinpath(vim.fn.stdpath("data"), "mason/bin/codelldb")
                end
                assert(vim.fn.executable(adapter) == 1, "CodeLLDB is not installed")
                dap.adapters.codelldb = {
                    type = "server",
                    port = "${port}",
                    executable = { command = adapter, args = { "--port", "${port}" } },
                }
            end
            dap.run({
                name = project.name,
                type = "codelldb",
                request = "launch",
                program = run.program,
                cwd = run.cwd,
                args = run.args,
                env = run.env,
            })
        else
            local argv = vim.list_extend({ run.program }, run.args)
            vim.cmd.new()
            local job = vim.fn.jobstart(argv, { term = true, cwd = run.cwd, env = run.env })
            assert(job > 0, "Could not start " .. run.program)
            vim.cmd.startinsert()
        end
    end,
}
return M
