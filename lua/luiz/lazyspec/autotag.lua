local tag_editing = { enable_close = true, enable_rename = true }

return {
    "windwp/nvim-ts-autotag",
    cond = vim.env.NVIM_THIN ~= "1",
    ft = { "html", "javascriptreact", "typescriptreact" },
    opts = {
        opts = { enable_close = false, enable_rename = false },
        per_filetype = {
            html = tag_editing,
            javascriptreact = tag_editing,
            typescriptreact = tag_editing,
        },
    },
}
