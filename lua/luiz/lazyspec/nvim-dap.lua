return {
    "mfussenegger/nvim-dap",
    cond = vim.env.NVIM_THIN ~= "1",
    setup = true;
    config = function()
        require("luiz.remap").register_dap_keymaps()
    end,
}
