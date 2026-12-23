return {
    {
        "L3MON4D3/LuaSnip",
        version = "v2.*",
        build = "make install_jsregexp",

        config = function()
            require("luiz.remap").register_luasnip_keymaps()

            --[[
            vim.api.nvim_create_autocmd({ "BufRead", "BufNewFile" }, {
                pattern = "*.js",
                callback = function()
                    vim.bo.filetype = "javascriptreact"
                end,
            })
            --]]
        end,
    }
}
