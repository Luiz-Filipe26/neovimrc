local BUILD_FILES = {
    "pom.xml",
    "settings.gradle",
    "settings.gradle.kts",
    "build.gradle",
    "build.gradle.kts",
}

local M, P

M = {
    ---Find the directory of the whole build that contains a Java file.
    ---@param filename string
    ---@return string
    find = function(filename)
        local directory = vim.fs.dirname(vim.uv.fs_realpath(filename) or filename)
        local build_file = vim.fs.find(BUILD_FILES, { path = directory, upward = true })[1]
        if not build_file then
            return vim.fs.root(directory, ".git") or directory
        end

        local build_directory = vim.fs.dirname(build_file)
        if vim.fs.basename(build_file) == "pom.xml" then
            return P.find_maven_root(build_directory)
        end
        return vim.fs.root(build_directory, { "settings.gradle", "settings.gradle.kts" }) or build_directory
    end,
}

P = {
    -- A POM above the module does not prove that both belong to the same build.
    -- Only a POM that lists the module makes them one project.
    find_maven_root = function(module_directory)
        local root = module_directory
        for directory in vim.fs.parents(module_directory) do
            if P.lists_module(directory, root) then root = directory end
        end
        return root
    end,

    lists_module = function(directory, module_directory)
        local pom = vim.fs.joinpath(directory, "pom.xml")
        if not vim.uv.fs_stat(pom) then return false end

        local content = table.concat(vim.fn.readfile(pom), "\n"):gsub("<!%-%-.-%-%->", "")
        for module in content:gmatch("<module>%s*(.-)%s*</module>") do
            local path = vim.fs.normalize(vim.fs.joinpath(directory, module))
            if path == module_directory or path == vim.fs.joinpath(module_directory, "pom.xml") then
                return true
            end
        end
        return false
    end,
}

return M
