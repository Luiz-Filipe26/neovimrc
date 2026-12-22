local filesystem = require("basis.filesystem")

local PROJECTS_FILE = vim.fn.stdpath("data") .. "/lua_projects.json"
local CONFIG_LIBRARY_EXCLUSIONS = {
    ["nvim-lspconfig"] = true,
    ["none-ls.nvim"] = true,
    ["mason.nvim"] = true,
}

---@class LuaProjectSettings
---@field environment "neovim"
---@field libraries? string[]

local M, P

M = {
    ---@type fun(bufnr: integer, on_dir: fun(root: string?))
    select_root = function(bufnr, on_dir)
        local filename = vim.uv.fs_realpath(vim.api.nvim_buf_get_name(bufnr))
        local plugin = filename and P.find_installed_plugin(filename)
        if not filename or not plugin then
            local root = vim.fs.root(bufnr, vim.lsp.config.lua_ls.root_markers)
            on_dir(root and vim.uv.fs_realpath(root))
            return
        end

        local plugin_root = vim.uv.fs_realpath(plugin.dir)
        local config_root = vim.uv.fs_realpath(vim.fn.stdpath("config"))
        for _, client in ipairs(vim.lsp.get_clients({ name = "lua_ls" })) do
            local root = client.config.root_dir
            if root and vim.uv.fs_realpath(root) == config_root and not client:is_stopped() then
                -- Query the effective setting because the Neovimrc's .luarc may override the list.
                local sent = client:request("workspace/executeCommand", {
                    command = "lua.getConfig",
                    arguments = { { uri = vim.uri_from_fname(root), key = "Lua.workspace.library" } },
                }, function(err, libraries)
                    if not err and type(libraries) == "table" and not client:is_stopped() then
                        for _, path in ipairs(libraries) do
                            local library = filesystem.canonicalize_path(path, root)
                            if library and vim.fs.relpath(library, filename) then
                                on_dir(root)
                                return
                            end
                        end
                    end
                    on_dir(plugin_root)
                end, bufnr)
                if sent then
                    return
                end
            end
        end

        on_dir(plugin_root)
    end,

    ---@type lsp.Handler
    handle_configuration = function(err, params, ctx)
        local response = vim.lsp.handlers["workspace/configuration"](err, params, ctx)
        local client = vim.lsp.get_client_by_id(ctx.client_id)
        local client_root = client and client.config.root_dir
        local root = client_root and vim.uv.fs_realpath(client_root)
        if not response or not root then
            return response
        end

        for index, item in ipairs(params.items) do
            if item.section == "Lua" and item.scopeUri
                and vim.uv.fs_realpath(vim.uri_to_fname(item.scopeUri)) == root
            then
                local libraries = P.get_neovim_libraries(root)
                if libraries then
                    response[index] = vim.tbl_deep_extend("force", response[index], {
                        runtime = { version = "LuaJIT", path = { "lua/?.lua", "lua/?/init.lua" } },
                        workspace = { checkThirdParty = false, library = libraries },
                    })
                end
            end
        end
        return response
    end,
}

P = {
    ---@param path string Canonical file or directory path.
    ---@return LazyPlugin?
    find_installed_plugin = function(path)
        local lazy = require("lazy.core.config")
        local lazy_root = vim.uv.fs_realpath(lazy.options.root)
        if not lazy_root then
            return nil
        end
        local relative = vim.fs.relpath(lazy_root, path)
        local name = relative and relative:match("^[^/]+")
        if not name then
            return nil
        end
        local plugin = lazy.plugins[name]
        -- A dev checkout can have the same name as a clone still present under the Lazy root.
        if plugin and vim.uv.fs_realpath(plugin.dir) == vim.fs.joinpath(lazy_root, name) then
            return plugin
        end
    end,

    ---@param root string
    ---@return string[]?
    get_neovim_libraries = function(root)
        local paths = {}
        if root == vim.uv.fs_realpath(vim.fn.stdpath("config")) then
            for name, plugin in pairs(require("lazy.core.config").plugins) do
                if not CONFIG_LIBRARY_EXCLUSIONS[name] and vim.fn.isdirectory(plugin.dir) == 1 then
                    local path = vim.uv.fs_realpath(plugin.dir)
                    if path then
                        paths[path] = true
                    end
                end
            end
        else
            local plugin = P.find_installed_plugin(root)
            if plugin then
                P.collect_plugin_dependency_paths(plugin, paths)
            else
                local project = P.read_registered_project(root)
                if not project then
                    return nil
                end
                for _, path in ipairs(project.libraries or {}) do
                    local canonical, issue = filesystem.canonicalize_path(path, root)
                    if canonical then
                        paths[canonical] = true
                    else
                        local detail = issue or "path does not exist"
                        vim.notify(("LuaLS library %s for %s: %s"):format(path, root, detail), vim.log.levels.ERROR)
                    end
                end
            end
        end

        paths[assert(vim.uv.fs_realpath(vim.env.VIMRUNTIME))] = true
        paths[root] = nil
        local libraries = vim.tbl_keys(paths)
        table.sort(libraries)
        return libraries
    end,

    ---@param plugin LazyPlugin
    ---@param paths table<string, true>
    collect_plugin_dependency_paths = function(plugin, paths)
        local plugins = require("lazy.core.config").plugins
        local visited = { [plugin.name] = true }

        ---@param owner LazyPlugin
        local function collect_dependencies(owner)
            for _, name in ipairs(owner.dependencies or {}) do
                local dependency = plugins[name]
                if dependency and not visited[name] then
                    visited[name] = true
                    if vim.fn.isdirectory(dependency.dir) == 1 then
                        local path = vim.uv.fs_realpath(dependency.dir)
                        if path then
                            paths[path] = true
                        end
                    end
                    collect_dependencies(dependency)
                end
            end
        end

        collect_dependencies(plugin)
    end,

    ---@param root string
    ---@return LuaProjectSettings?
    read_registered_project = function(root)
        local info, issue, code = vim.uv.fs_stat(PROJECTS_FILE)
        if not info then
            if code ~= "ENOENT" then
                vim.notify(("LuaLS could not open %s: %s"):format(PROJECTS_FILE, issue), vim.log.levels.ERROR)
            end
            return nil
        end
        local read, lines = pcall(vim.fn.readfile, PROJECTS_FILE)
        if not read then
            vim.notify(("LuaLS could not read %s: %s"):format(PROJECTS_FILE, lines), vim.log.levels.ERROR)
            return nil
        end

        local decoded, projects = pcall(vim.json.decode, table.concat(lines, "\n"))
        if not decoded then
            vim.notify(("Invalid JSON in %s: %s"):format(PROJECTS_FILE, projects), vim.log.levels.ERROR)
            return nil
        end
        if type(projects) ~= "table" or vim.islist(projects) then
            vim.notify(("Invalid LuaLS project settings in %s: expected a JSON object keyed by project root")
                :format(PROJECTS_FILE), vim.log.levels.ERROR)
            return nil
        end

        local registered_path
        for path in pairs(projects) do
            if filesystem.canonicalize_path(path, vim.fs.dirname(PROJECTS_FILE)) == root then
                if registered_path then
                    vim.notify(("Ambiguous LuaLS project settings for %s in %s: multiple keys resolve to this root")
                        :format(root, PROJECTS_FILE),
                        vim.log.levels.ERROR)
                    return nil
                end
                registered_path = path
            end
        end
        if not registered_path then
            return nil
        end

        local project = projects[registered_path]
        if type(project) ~= "table" or project.environment ~= "neovim"
            or (project.libraries ~= nil and (not vim.islist(project.libraries)
                or not vim.iter(project.libraries):all(function(library)
                    return type(library) == "string" and library ~= ""
                end)))
        then
            vim.notify(("Invalid LuaLS project settings for %s in %s"):format(registered_path, PROJECTS_FILE),
                vim.log.levels.ERROR)
            return nil
        end
        return project
    end,
}

return M
