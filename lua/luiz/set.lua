vim.g.mapleader = " "
vim.g.maplocalleader = "\\"

vim.opt.guicursor = "n-v-i-c:block-Cursor"

vim.opt.nu = true
vim.opt.relativenumber = true

vim.opt.tabstop = 4
vim.opt.softtabstop = 4
vim.opt.shiftwidth = 4
vim.opt.expandtab = true

vim.opt.smartindent = true

vim.opt.wrap = false

local prose_filetypes = { text = true, markdown = true, gitcommit = true, mail = true }

vim.api.nvim_create_autocmd("FileType", {
    group = vim.api.nvim_create_augroup("luiz_prose_wrap", { clear = true }),
    callback = function()
        vim.opt_local.wrap = prose_filetypes[vim.bo.filetype] == true
    end,
})

vim.opt.ignorecase = true
vim.opt.smartcase = true

vim.opt.swapfile = false
vim.opt.backup = false
vim.opt.undodir = os.getenv("USERPROFILE") or os.getenv("HOME") .. "/.vim/undodir"
vim.opt.undofile = true

vim.opt.hlsearch = false
vim.opt.incsearch = true

vim.opt.termguicolors = true

vim.opt.scrolloff = 8
vim.opt.signcolumn = "yes"
vim.opt.isfname:append("@-@")

vim.opt.updatetime = 50

vim.opt.colorcolumn = "80"

vim.opt.fileformats = "unix,dos"
vim.opt.fileformat = "unix"

vim.g.netrw_browse_split = 0
vim.g.netrw_banner = 0
vim.g.netrw_winsize = 25

local python_host = vim.fn.expand("~/.local/bin/pynvim-python")

if vim.fn.executable(python_host) == 1 then
    vim.g.python3_host_prog = python_host
end

if vim.env.TERMUX_VERSION then
    vim.g.clipboard = {
        name = "termux",
        copy = { ["+"] = "termux-clipboard-set", ["*"] = "termux-clipboard-set" },
        paste = { ["+"] = "termux-clipboard-get", ["*"] = "termux-clipboard-get" },
        cache_enabled = 0,
    }
end
