return {
    'VonHeikemen/lsp-zero.nvim',
    branch = 'v3.x',
    dependencies = {
        { 'neovim/nvim-lspconfig' },
        { 'hrsh7th/nvim-cmp' },
        { 'hrsh7th/cmp-nvim-lsp' },
        { 'L3MON4D3/LuaSnip' },
        { 'saadparwaiz1/cmp_luasnip' },
        { 'hrsh7th/cmp-nvim-lsp-signature-help' },
        { 'yioneko/nvim-vtsls' },
    },

    config = function()
        local thin = vim.env.NVIM_THIN == "1"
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

        enable("lua_ls", {
            handlers = {
                ["workspace/configuration"] = function(err, params, ctx)
                    local response = vim.lsp.handlers["workspace/configuration"](err, params, ctx)
                    local client = vim.lsp.get_client_by_id(ctx.client_id)
                    local root = client and client.config.root_dir
                    local config_root = vim.uv.fs_realpath(vim.fn.stdpath("config"))
                    if not response or not root or vim.uv.fs_realpath(root) ~= config_root then
                        return response
                    end

                    for index, item in ipairs(params.items or {}) do
                        if item.section == "Lua" and item.scopeUri
                            and vim.uv.fs_realpath(vim.uri_to_fname(item.scopeUri)) == config_root
                        then
                            local runtime = assert(vim.uv.fs_realpath(vim.fn.expand("$VIMRUNTIME")))
                            local library_paths = { [runtime] = true }
                            for name, plugin in pairs(require("lazy.core.config").plugins) do
                                if name ~= "nvim-lspconfig" and name ~= "none-ls.nvim" and name ~= "mason.nvim"
                                    and vim.fn.isdirectory(plugin.dir) == 1
                                then
                                    local path = vim.uv.fs_realpath(plugin.dir)
                                    if path then
                                        library_paths[path] = true
                                    end
                                end
                            end
                            local libraries = vim.tbl_keys(library_paths)
                            table.sort(libraries)

                            response[index] = vim.tbl_deep_extend("force", response[index], {
                                runtime = { version = "LuaJIT", path = { "lua/?.lua", "lua/?/init.lua" } },
                                workspace = { checkThirdParty = false, library = libraries },
                            })
                        end
                    end
                    return response
                end,
            },
            settings = {
                Lua = { diagnostics = { globals = { "vim", "it", "describe" } } }
            }
        })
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
            settings = {
                css = {
                    lint = {
                        unknownAtRules = "ignore"
                    }
                }
            }
        })
        local cmp = require('cmp')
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
            mapping = cmp.mapping.preset.insert(require('luiz.remap').cmp_remaps()),
            sources = cmp.config.sources(
                { { name = 'nvim_lsp' }, { name = 'luasnip' }, { name = 'nvim_lsp_signature_help' } },
                { { name = 'buffer' } }),
        })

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
