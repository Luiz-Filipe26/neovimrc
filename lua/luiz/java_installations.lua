---@class JavaInstallation
---@field home string
---@field major integer

local M, P

M = {
    ---Find a JDK managed by SDKMAN.
    ---@param major integer
    ---@return JavaInstallation?
    find_in_sdkman = function(major)
        return vim.iter(P.list_jdks(P.sdkman_directory())):find(function(jdk) return jdk.major == major end)
    end,

    ---List one installed JDK for each Java version, preferring those from SDKMAN.
    ---@return JavaInstallation[]
    list = function()
        local jdks = P.list_jdks(P.sdkman_directory())
        vim.list_extend(jdks, P.list_jdks("/usr/lib/jvm"))

        local listed = {}
        return vim.tbl_filter(function(jdk)
            local is_new = not listed[jdk.major]
            listed[jdk.major] = true
            return is_new
        end, jdks)
    end,
}

P = {
    sdkman_directory = function()
        return vim.fs.joinpath(vim.env.SDKMAN_DIR or vim.fs.normalize("~/.sdkman"), "candidates/java")
    end,

    ---@return JavaInstallation[]
    list_jdks = function(directory)
        local jdks = {}
        for name in vim.fs.dir(directory) do
            local home = vim.fs.joinpath(directory, name)
            local major = P.read_major_version(home)
            -- SDKMAN's "current" changes with `sdk default`.
            if name ~= "current" and major and vim.fn.executable(vim.fs.joinpath(home, "bin/javac")) == 1 then
                jdks[#jdks + 1] = { home = home, major = major }
            end
        end
        return jdks
    end,

    read_major_version = function(home)
        local release = vim.fs.joinpath(home, "release")
        if not vim.uv.fs_stat(release) then return end

        local version = table.concat(vim.fn.readfile(release), "\n"):match('JAVA_VERSION="([^"]+)"')
        -- Java 8 identifies itself as 1.8.
        return version and tonumber(version:match("^1%.(%d+)") or version:match("^%d+"))
    end,
}

return M
