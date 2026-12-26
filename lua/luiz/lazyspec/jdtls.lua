-- The Java that runs the server is independent of the one each project uses.
local SERVER_JAVA_VERSION = 25

local function list_runtimes()
    return vim.tbl_map(function(jdk)
        return {
            name = "JavaSE-" .. (jdk.major == 8 and "1.8" or jdk.major),
            path = jdk.home,
        }
    end, require("luiz.java_installations").list())
end

local function create_command(java_home, root)
    local package = vim.fs.joinpath(vim.fn.stdpath("data"), "mason/packages/jdtls")
    -- The hash separates projects and worktrees whose directories share a name.
    local data_name = vim.fs.basename(root) .. "-" .. vim.fn.sha256(root):sub(1, 8)
    return {
        vim.fs.joinpath(package, "bin/jdtls"),
        "--java-executable", vim.fs.joinpath(java_home, "bin/java"),
        "--jvm-arg=-javaagent:" .. vim.fs.joinpath(package, "lombok.jar"),
        "-data", vim.fs.joinpath(vim.fn.stdpath("cache"), "jdtls", data_name),
    }
end

local function start_server(bufnr)
    local filename = vim.api.nvim_buf_get_name(bufnr)
    -- Library classes open as jdt:// buffers and are attached by nvim-jdtls.
    if filename == "" or filename:find("^%a[%w+.-]*://") then return end

    local server_java = require("luiz.java_installations").find_in_sdkman(SERVER_JAVA_VERSION)
    if not server_java then
        vim.notify_once(
            ("Java support is off: the language server needs a Java %d installed by SDKMAN. "
                .. "Run `sdk list java`, install a %d version and reopen the file."):format(
                SERVER_JAVA_VERSION, SERVER_JAVA_VERSION),
            vim.log.levels.WARN)
        return
    end

    local root = require("luiz.java_project_root").find(filename)
    require("jdtls").start_or_attach({
        cmd = create_command(server_java.home, root),
        root_dir = root,
        capabilities = require("lsp-zero").get_capabilities(),
        settings = {
            java = {
                configuration = {
                    runtimes = list_runtimes(),
                    updateBuildConfiguration = "automatic",
                },
                import = { generatesMetadataFilesAtProjectRoot = false },
            },
        },
    }, nil, { bufnr = bufnr })
end

local function reimport_project()
    local client = vim.lsp.get_clients({ name = "jdtls", bufnr = 0 })[1]
    if not client then
        vim.notify("No Java project is attached to this buffer", vim.log.levels.WARN)
        return
    end

    client:request("workspace/executeCommand", { command = "java.project.import", arguments = {} }, function(err)
        if err then
            vim.notify("Java project reimport failed: " .. err.message, vim.log.levels.ERROR)
        else
            vim.notify("Java project reimport started")
        end
    end)
end

return {
    "mfussenegger/nvim-jdtls",
    cond = vim.env.NVIM_THIN ~= "1",
    ft = "java",
    dependencies = { "VonHeikemen/lsp-zero.nvim" },
    config = function()
        vim.api.nvim_create_autocmd("FileType", {
            group = vim.api.nvim_create_augroup("LuizJava", { clear = true }),
            pattern = "java",
            callback = function(event) start_server(event.buf) end,
        })
        vim.api.nvim_create_user_command("JavaReimport", reimport_project, { desc = "Reimport the Java project" })
    end,
}
