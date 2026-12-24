return {
    'VonHeikemen/lsp-zero.nvim',
    branch = 'v3.x',
    dependencies = {
        { 'neovim/nvim-lspconfig' },
        { 'hrsh7th/nvim-cmp' },
        { 'hrsh7th/cmp-nvim-lsp' },
        { 'L3MON4D3/LuaSnip' },
        { 'hrsh7th/cmp-nvim-lsp-signature-help' },
        { 'yioneko/nvim-vtsls' },
    },

    config = function()
        local thin = vim.env.NVIM_THIN == "1"
        local remap = require("luiz.remap")
        local lsp_zero = require('lsp-zero')
        if not thin then
            require('mason-lspconfig').setup({
                ensure_installed = {},
                handlers = nil,
            })
        end

        local capabilities = lsp_zero.get_capabilities()

        local function enable(name, opts)
            if thin then
                return
            end

            opts = opts or {}
            opts.capabilities = vim.tbl_deep_extend("force", opts.capabilities or {}, capabilities)
            vim.lsp.config(name, opts)
            vim.lsp.enable(name)
        end

        if not thin then
            local lua_ls_workspaces = require("luiz.lua_ls_workspaces")
            enable("lua_ls", {
                root_dir = lua_ls_workspaces.select_root,
                handlers = {
                    ["workspace/configuration"] = lua_ls_workspaces.handle_configuration,
                },
            })
        end
        enable("clangd", {
            filetypes = { "c", "cpp", "objc", "objcpp", "cuda" },
        })
        enable("vtsls", {
            settings = {
                vtsls = {
                    enableMoveToFileCodeAction = true,
                    autoUseWorkspaceTsdk = true,
                    experimental = { completion = { enableServerSideFuzzyMatch = true } },
                },
                typescript = {
                    updateImportsOnFileMove = "always",
                    suggest = { completeFunctionCalls = true },
                    tsserver = {
                        maxTsServerMemory = 8192,
                        experimental = { enableProjectDiagnostics = true },
                    },
                },
            },
        })
        enable("cssls", {
            filetypes = { "scss", "less" },
            settings = {
                scss = {
                    lint = {
                        unknownAtRules = "warning"
                    }
                },
                less = {
                    lint = {
                        unknownAtRules = "warning"
                    }
                }
            }
        })
        -- Mason does not expose this auxiliary executable in its package manifest.
        local tailwind_css_language_server = vim.fn.stdpath("data")
            .. "/mason/packages/tailwindcss-language-server/node_modules/.bin/css-language-server"
        enable("tailwind_css_language_mode", {
            cmd = { tailwind_css_language_server, "--stdio" },
            filetypes = { "css" },
            get_language_id = function(_, filetype)
                if filetype == "css" then
                    return "tailwindcss"
                end
                return filetype
            end,
            init_options = { provideFormatter = false },
            settings = { css = { validate = true } },
        })
        enable("tailwindcss", {
            filetypes = { "css", "html", "javascriptreact", "typescriptreact" },
            settings = { tailwindCSS = { validate = true } },
        })
        local cmp = require('cmp')
        local request_completion
        if not thin then
            request_completion = require("luiz.emmet_completion").setup()
        end

        enable("html", {
            init_options = { provideFormatter = false },
            settings = { html = { autoClosingTags = false } },
        })
        enable("emmet_language_server", {
            filetypes = { "html", "javascriptreact", "typescriptreact" },
        })
        local previous_cmp_enabled = cmp.get_config().enabled
        cmp.setup({
            enabled = function()
                local buffer_options = vim.bo
                if buffer_options.buftype == "nofile" and buffer_options.bufhidden == "wipe"
                    and not buffer_options.buflisted and buffer_options.filetype == ""
                then
                    return false
                end
                if type(previous_cmp_enabled) == "function" then
                    return previous_cmp_enabled()
                end
                return previous_cmp_enabled == true
            end,
            snippet = { expand = function(args) require('luasnip').lsp_expand(args.body) end },
            mapping = cmp.mapping.preset.insert(remap.create_cmp_mappings(request_completion)),
            sources = cmp.config.sources(
                { { name = 'nvim_lsp' }, { name = 'nvim_lsp_signature_help' } },
                { { name = 'buffer' } }),
        })

        if not thin then
            remap.register_lsp_keymaps()
        end

        local orig_handler = vim.lsp.handlers["textDocument/publishDiagnostics"]
        vim.lsp.handlers["textDocument/publishDiagnostics"] = function(err, result, ctx, config)
            if result and result.uri and result.uri:find("node_modules") then
                result.diagnostics = {}
            end
            orig_handler(err, result, ctx, config)
        end


        vim.diagnostic.config({
            float = { focusable = false, style = "minimal", border = "rounded", source = true, header = "", prefix = "" },
        })
    end,
}
