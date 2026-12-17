local LIBRARY_KINDS = { static_library = "STATIC", shared_library = "SHARED" }
local GITIGNORE = "/build/\n/CMakeUserPresets.json\n/compile_commands.json\n"

local CMAKE_LISTS_TEMPLATE = [[
cmake_minimum_required(VERSION 3.25)
project("%s" LANGUAGES %s)

%s
target_include_directories(%s
    PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/src"%s
)
set_target_properties(%s PROPERTIES
    %s_STANDARD %s
    %s_STANDARD_REQUIRED YES
    %s_EXTENSIONS NO
)
]]

local SHARED_PRESETS_TEMPLATE = [[
{
  "version": 4,
  "configurePresets": [
    {
      "name": "dev",
      "displayName": "Development",
      "generator": %s,
      "binaryDir": "${sourceDir}/build/dev",
      "cacheVariables": {
        "CMAKE_BUILD_TYPE": "Debug",
        "CMAKE_EXPORT_COMPILE_COMMANDS": true
      }
    }
  ],
  "buildPresets": [
    { "name": "dev", "configurePreset": "dev" }
  ]
}
]]

local PERSONAL_PRESETS_TEMPLATE = [[
{
  "version": 4,
  "configurePresets": [
    {
      "name": "dev-local",
      "displayName": "Development (local compiler)",
      "inherits": "dev",
      "binaryDir": "${sourceDir}/build/dev-local",
      "cacheVariables": {
        "CMAKE_%s_COMPILER": %s
      }
    }
  ],
  "buildPresets": [
    { "name": "dev-local", "configurePreset": "dev-local" }
  ]
}
]]

local M, P

---@class CMakeBootstrapProjectTemplateRenderer
M = {
    ---Render the starter tree from validated inputs, before touching the destination.
    ---@param inputs CMakeBootstrap.Inputs
    ---@param compiler? string Absolute compiler path, when supplied.
    ---@return {path: string, content: string}[] files
    ---@return string[] subdirectories Parent directories precede their children.
    render = function(inputs, compiler)
        local target = inputs.target_name
        local library_kind = LIBRARY_KINDS[inputs.project_type]
        local extension = inputs.language == "C" and "c" or "cpp"
        local source_path = ("src/%s.%s"):format(library_kind and target or "main", extension)
        local files = {
            { path = "CMakeLists.txt", content = P.render_cmake_lists(inputs, source_path, library_kind) },
            { path = "CMakePresets.json", content = P.render_shared_presets(inputs.generator) },
            { path = ".gitignore", content = GITIGNORE },
        }
        local directories = { "src" }

        if library_kind then
            local header_extension = inputs.language == "C" and "h" or "hpp"
            local header_path = ("%s/%s.%s"):format(target, target, header_extension)
            local stem = target:gsub("[^A-Za-z0-9]+", "_"):gsub("^_", ""):gsub("_$", "")
            local symbol = "bootstrap_" .. (stem ~= "" and stem or "library")
            local signature = "int " .. symbol .. "_value(" .. (inputs.language == "C" and "void" or "") .. ")"
            local guard = symbol:upper() .. "_" .. header_extension:upper()
            directories[#directories + 1] = "include"
            directories[#directories + 1] = "include/" .. target
            files[#files + 1] = { path = "include/" .. header_path, content = P.render_library_header(signature, guard) }
            files[#files + 1] = { path = source_path, content = P.render_library_source(header_path, signature) }
        else
            local arguments = inputs.language == "C" and "void" or ""
            files[#files + 1] = { path = source_path, content = ("int main(%s)\n{\n    return 0;\n}\n"):format(arguments) }
        end

        if compiler then
            files[#files + 1] = { path = "CMakeUserPresets.json", content = P.render_personal_presets(inputs.language, compiler) }
        end
        return files, directories
    end,
}

---@class CMakeBootstrapProjectTemplateRendererPrivate
P = {
    ---@param inputs CMakeBootstrap.Inputs
    ---@param source string Relative source file path.
    ---@param library_kind? "STATIC"|"SHARED"
    ---@return string
    render_cmake_lists = function(inputs, source, library_kind)
        local target = inputs.target_name
        local add_target
        local public_include = ""
        if library_kind then
            add_target = ("add_library(%s %s %s)"):format(target, library_kind, source)
            public_include = '\n    PUBLIC "$<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/include>"'
        else
            add_target = ("add_executable(%s %s)"):format(target, source)
        end
        return CMAKE_LISTS_TEMPLATE:format(
            P.escape_project_name(inputs.project_name), inputs.language,
            add_target, target, public_include, target,
            inputs.language, inputs.standard:match("%d+$"), inputs.language, inputs.language
        )
    end,

    ---@param name string
    ---@return string
    escape_project_name = function(name)
        return (name:gsub('([\\"$])', '\\%1'))
    end,

    ---@param generator "Ninja"|"Unix Makefiles"
    ---@return string
    render_shared_presets = function(generator)
        return SHARED_PRESETS_TEMPLATE:format(vim.json.encode(generator))
    end,

    ---@param language "C"|"CXX"
    ---@param compiler string
    ---@return string
    render_personal_presets = function(language, compiler)
        local literal_compiler = compiler:gsub("%$", "${dollar}")
        return PERSONAL_PRESETS_TEMPLATE:format(language, vim.json.encode(literal_compiler))
    end,

    ---@param signature string
    ---@param guard string
    ---@return string
    render_library_header = function(signature, guard)
        return ("#ifndef %s\n#define %s\n\n%s;\n\n#endif\n"):format(guard, guard, signature)
    end,

    ---@param header string Relative to the public include directory.
    ---@param signature string
    ---@return string
    render_library_source = function(header, signature)
        return ('#include "%s"\n\n%s\n{\n    return 0;\n}\n'):format(header, signature)
    end,
}

return M
