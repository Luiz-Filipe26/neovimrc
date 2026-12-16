local lsp = require("luiz.lsp")
local M = {}
local uv = vim.uv
local database_name = "compile_commands.json"

local function absolute(root, path)
    return vim.fs.normalize(path:sub(1, 1) == "/" and path or vim.fs.joinpath(root, path))
end

local function configure_build_dir(cmake, args, root)
    -- CMake Tools dispatches configure as "-B ... -S ." or "--preset ...".
    if args[1] ~= "-B" and args[1] ~= "--preset" then return end
    local directory = tostring(cmake.get_build_directory())
    for i, arg in ipairs(args) do
        if arg == "-B" then
            directory = args[i + 1]
        elseif arg:sub(1, 2) == "-B" then
            directory = arg:sub(3)
        end
    end
    return absolute(root, directory)
end

local function database_from(root, build_dir)
    local database = uv.fs_realpath(vim.fs.joinpath(build_dir, database_name))
    if not database then return end

    -- A successful configure can leave an old database behind when export is disabled.
    local cache = vim.fs.joinpath(build_dir, "CMakeCache.txt")
    if vim.fn.filereadable(cache) == 0 then return end
    local source, export
    for _, line in ipairs(vim.fn.readfile(cache)) do
        source = line:match("^CMAKE_HOME_DIRECTORY:INTERNAL=(.+)$") or source
        export = line:match("^CMAKE_EXPORT_COMPILE_COMMANDS:[^=]+=(.*)$") or export
    end
    if source and uv.fs_realpath(source) == root
        and vim.tbl_contains({ "1", "ON", "TRUE", "YES", "Y" }, (export or ""):upper()) then
        return database
    end
end

local function publish_database(root, database)
    local link = vim.fs.joinpath(root, database_name)
    if uv.fs_realpath(link) == database then return true end
    local old = uv.fs_lstat(link)
    if not old then return uv.fs_symlink(database, link) end

    local target = old.type == "link" and uv.fs_readlink(link)
    if not target or vim.fs.basename(target) ~= database_name
        or not vim.fs.relpath(root, absolute(root, target)) then
        return nil, "the project already has its own " .. database_name
    end

    -- Keep the previous link usable if creating its replacement fails.
    local staging, err = uv.fs_mkdtemp(vim.fs.joinpath(root, ".nvim-cmake-XXXXXX"))
    if not staging then return nil, err end
    local replacement = vim.fs.joinpath(staging, database_name)
    local ok
    ok, err = uv.fs_symlink(database, replacement)
    if ok then
        ok, err = uv.fs_rename(replacement, link)
        if not ok then uv.fs_unlink(replacement) end
    end
    uv.fs_rmdir(staging)
    return ok, err
end

local function uses_database(client, root, database)
    if type(client.config.cmd) == "table" then
        for _, arg in ipairs(client.config.cmd) do
            local directory = arg:match("^%-%-compile%-commands%-dir=(.+)$")
            if directory then
                return uv.fs_realpath(vim.fs.joinpath(directory, database_name)) == database
            end
        end
    end
    for buf in pairs(client.attached_buffers) do
        local file = uv.fs_realpath(vim.api.nvim_buf_get_name(buf)) or vim.api.nvim_buf_get_name(buf)
        if vim.fs.relpath(root, file) then
            local nearest = vim.fs.find(database_name, { path = vim.fs.dirname(file), upward = true })[1]
            if nearest and uv.fs_realpath(nearest) == database then return true end
        end
    end
    return false
end

local function refresh_clangd(root, build_dir)
    local database = database_from(root, build_dir)
    if not database then
        vim.notify("CMake configured without a usable compilation database in " .. build_dir, vim.log.levels.WARN)
        return
    end
    local published, err = publish_database(root, database)
    if not published then
        vim.notify("CMake configured, but clangd database was not published: " .. err, vim.log.levels.WARN)
        return
    end

    for _, client in ipairs(vim.lsp.get_clients({ name = "clangd" })) do
        if uses_database(client, root, database) then
            lsp.restart_client(client)
        end
    end
end

function M.setup()
    local cmake = require("cmake-tools")
    local executors = require("cmake-tools.executors")
    local quickfix = executors.quickfix
    local name = "quickfix_with_clangd"
    local defaults = require("cmake-tools.const").cmake_executor.default_opts.quickfix

    -- Capture cwd and build directory at process launch, before another
    -- project can change CMake Tools' current configuration.
    executors[name] = vim.tbl_extend("force", quickfix, {
        run = function(cmd, env_script, env, args, cwd, opts, on_exit, on_output)
            local root = uv.fs_realpath(cwd)
            local build_dir = root and configure_build_dir(cmake, args, root)
            quickfix.run(cmd, env_script, env, args, cwd, opts, function(code)
                if on_exit then on_exit(code) end
                if code == 0 and build_dir then refresh_clangd(root, build_dir) end
            end, on_output)
        end,
    })
    cmake.setup({
        cmake_virtual_text_support = false,
        cmake_executor = { name = name, default_opts = { [name] = defaults } },
        cmake_compile_commands_options = { action = "none" },
    })
end

return M
