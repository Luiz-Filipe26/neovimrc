return {
    "Civitasv/cmake-tools.nvim",
    cond = vim.env.NVIM_THIN ~= "1",
    dependencies = { "nvim-lua/plenary.nvim" },
    config = function ()
        require("luiz.cmake_configure").setup()
        require("luiz.remap").register_cmake_tools_keymaps()
    end
}
