return {
    'nvim-telescope/telescope.nvim',
    version = '0.1.x',
    dependencies = {
        {'nvim-lua/plenary.nvim'}
    },
    config = function(_, opts)
        require("telescope").setup(opts)
        require("luiz.remap").register_telescope_keymaps()
    end,
}
