local remap = require("luiz.remap")

local LSP_SERVER_BY_FILETYPE = {
    c = "clangd",
    ["c.doxygen"] = "clangd",
    cpp = "clangd",
    ["cpp.doxygen"] = "clangd",
    cuda = "clangd",
    objc = "clangd",
    objcpp = "clangd",
    lua = "lua_ls",
}

local FORMATTER_BY_FILETYPE = {
    astro = "prettier",
    css = "prettier",
    graphql = "prettier",
    handlebars = "prettier",
    html = "prettier",
    htmlangular = "prettier",
    javascript = "prettier",
    javascriptreact = "prettier",
    json = "prettier",
    json5 = "prettier",
    jsonc = "prettier",
    less = "prettier",
    markdown = "prettier",
    ["markdown.mdx"] = "prettier",
    proto = "clang-format",
    scss = "prettier",
    svelte = "prettier",
    typescript = "prettier",
    typescriptreact = "prettier",
    vue = "prettier",
    yaml = "prettier",
}

local function format_current_buffer()
    local bufnr = vim.api.nvim_get_current_buf()
    local filetype = vim.bo[bufnr].filetype
    local server = LSP_SERVER_BY_FILETYPE[filetype]
    local formatter = FORMATTER_BY_FILETYPE[filetype]
    if not server and not formatter then
        local detail = filetype == "" and "buffer has no filetype" or ("filetype " .. filetype)
        vim.notify("No formatting authority defined for " .. detail, vim.log.levels.WARN)
        return
    end

    local conform = require("conform")
    ---@type conform.FormatOpts
    local opts = { bufnr = bufnr, async = true, quiet = true }
    if server then
        local client = vim.lsp.get_clients({
            bufnr = bufnr,
            name = server,
            method = "textDocument/formatting",
        })[1]
        if not client then
            vim.notify(server .. " is unavailable for formatting this buffer", vim.log.levels.WARN)
            return
        end
        opts.id = client.id
        opts.formatters = {}
        opts.lsp_format = "prefer"
    else
        local info = conform.get_formatter_info(formatter, bufnr)
        if not info.available then
            vim.notify(formatter .. " is unavailable: " .. info.available_msg, vim.log.levels.WARN)
            return
        end
        opts.formatters = { formatter }
        opts.lsp_format = "never"
    end

    conform.format(opts, function(issue)
        if issue then
            vim.notify("Formatting failed: " .. issue, vim.log.levels.WARN)
        end
    end)
end

local enabled = vim.env.NVIM_THIN ~= "1"

return {
    "stevearc/conform.nvim",
    cond = enabled,
    lazy = true,
    opts = {},
    init = function()
        if enabled then
            remap.register_formatting_keymap(format_current_buffer)
        end
    end,
}
