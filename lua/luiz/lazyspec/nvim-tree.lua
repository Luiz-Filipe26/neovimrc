-- Each line fits the 30 columns of the tree window.
local WINBAR = "- up  + enter  s open  g? help"
local STATUSLINE = "a new  r rename  d trash"

local function show_key_hints()
    local win = require("nvim-tree.api").tree.winid()
    vim.api.nvim_set_option_value("winbar", WINBAR, { win = win, scope = "local" })
    vim.api.nvim_set_option_value("statusline", STATUSLINE, { win = win, scope = "local" })
end

return {
    "nvim-tree/nvim-tree.lua",
    lazy = false,
    opts = {
        filters = { dotfiles = false },
        git = { enable = true, ignore = false },

        disable_netrw = true,
        hijack_cursor = true,
        sync_root_with_cwd = true,
        update_focused_file = { enable = true, update_root = true },
        -- The tree follows the focused file without changing the cwd that searches use.
        actions = { change_dir = { enable = false } },

        view = {
            width = 30,
            preserve_window_proportions = true,
            side = "left",
        },

        renderer = {
            root_folder_label = false,
            highlight_git = true,

            indent_markers = { enable = true },

            icons = {
                show = {
                    file = false,
                    folder = false,
                    folder_arrow = true,
                    git = false,
                    modified = false,
                },

                glyphs = {
                    default = "",
                    symlink = "",
                    bookmark = "Bm",
                    modified = "*",
                    folder = {
                        arrow_closed = ">",
                        arrow_open = "v",
                        default = "",
                        open = "",
                        empty = "",
                        empty_open = "",
                        symlink = "",
                        symlink_open = "",
                    },
                    git = {
                        unstaged = "[M]",
                        staged = "[S]",
                        unmerged = "[U]",
                        renamed = "[R]",
                        untracked = "[?]",
                        deleted = "[D]",
                        ignored = "[!]",
                    },
                },
            },
        },
    },
    config = function(_, opts)
        local remap = require("luiz.remap")
        opts.on_attach = remap.register_nvim_tree_buffer_keymaps
        require("nvim-tree").setup(opts)
        remap.register_nvim_tree_keymaps()

        local events = require("nvim-tree.api").events
        events.subscribe(events.Event.TreeOpen, show_key_hints)
    end,
}
