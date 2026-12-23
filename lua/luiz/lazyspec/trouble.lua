return {
    {
        "folke/trouble.nvim",
        config = function()
            require("trouble").setup({
            })
            require("luiz.remap").register_trouble_keymaps()
        end
    },
}
