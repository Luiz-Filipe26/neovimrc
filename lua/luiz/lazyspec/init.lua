return {
    {
        "theprimeagen/harpoon",
        config = function()
            require("luiz.remap").register_harpoon_keymaps()
        end,
    },
    {
        "j-hui/fidget.nvim",
        config = true
    },
    {
        "axkirillov/unified.nvim",
        lazy = false,
        cmd = "Unified",
        opts = {
            file_tree = {
                enabled = false,
            },
        },
        config = function(_, opts)
            require("unified").setup(opts)
            require("luiz.remap").register_unified_keymaps()
        end,
    },
    { "neovim/nvim-lspconfig" },
    { "folke/tokyonight.nvim" },
    {
        "folke/trouble.nvim",
        config = function()
            require("trouble").setup {
                icons = false,
            }
        end
    },
    {
        "NvChad/nvim-colorizer.lua",
        config = function()
            require("colorizer").setup({
                display = { disable_document_color = false },
            })
        end
    },
    {
        'barrett-ruth/live-server.nvim',
        cond = vim.env.NVIM_THIN ~= "1",
        build = 'npm install -g live-server',
        cmd = { 'LiveServerStart', 'LiveServerStop' },
        config = true
    },
    { "theprimeagen/vim-be-good" },
    { "theprimeagen/refactoring.nvim" },
    { "folke/zen-mode.nvim" },
    --{ "github/copilot.vim" },
    { "eandrju/cellular-automaton.nvim" },
}
