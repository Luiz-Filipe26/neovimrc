local map = vim.keymap.set
local function nmap(...) map("n", ...) end
local function vmap(...) map("v", ...) end
local function imap(...) map("i", ...) end
local function xmap(...) map("x", ...) end
local function tmap(...) map("t", ...) end
local function nvmap(...) map({ "n", "v" }, ...) end

return {
    register_editor_keymaps = function()
        --nmap("<leader>pv", vim.cmd.Ex)

        vmap("J", ":m '>+1<CR>gv=gv")
        vmap("K", ":m '<-2<CR>gv=gv")

        nmap("J", "mzJ`z")
        nmap("<C-d>", "<C-d>zz")
        nmap("<C-u>", "<C-u>zz")
        nmap("<C-p>", "<C-b>", { desc = "Scroll one page backward" })
        nmap("n", "nzzzv")
        nmap("N", "Nzzzv")

        -- greatest remap ever
        xmap("<leader>P", [["_dP]])
        nvmap("<leader>p", [["+p]])

        -- my personal remap

        -- next greatest remap ever : asbjornHaland
        nvmap("<leader>y", [["+y]])
        nmap("<leader>Y", [["+Y]])

        nvmap("<leader>d", [["_d]])

        imap("<C-c>", "<Esc>")

        nmap("Q", "<nop>")
        -- Session switching will be designed with the tmux-centered project workflow in block 3.6.
        -- nmap("<leader>ts", ...)

        nmap("<C-k>", "<cmd>cnext<CR>zz")
        nmap("<C-j>", "<cmd>cprev<CR>zz")
        nmap("<leader>k", "<cmd>lnext<CR>zz")
        nmap("<leader>j", "<cmd>lprev<CR>zz")

        nmap("<leader>s", [[:%s/\<<C-r><C-w>\>/<C-r><C-w>/gI<Left><Left><Left>]])
        nmap("<leader>x", "<cmd>!chmod +x %<CR>", { silent = true })

        tmap("<Esc>", "<C-\\><C-n>")
    end,

    register_quickfix_keymaps = function()
        vim.api.nvim_create_autocmd("FileType", {
            pattern = "qf",
            callback = function(event)
                vim.keymap.set("n", "<CR>", function()
                    local list_window = vim.api.nvim_get_current_win()
                    local list_info = vim.fn.getwininfo(list_window)[1]
                    local jump_command = list_info.loclist == 1 and ":.ll" or ":.cc"

                    vim.cmd(jump_command)
                    vim.api.nvim_win_close(list_window, true)
                end, { buffer = event.buf, desc = "Open selected list entry and close list" })

                vim.keymap.set("n", "o", function()
                    local current_window = vim.api.nvim_get_current_win()
                    local list_info = vim.fn.getwininfo(current_window)[1]
                    local jump_command = list_info.loclist == 1 and ":.ll" or ":.cc"

                    vim.cmd(jump_command)
                end, { buffer = event.buf, desc = "Open selected list entry and keep list" })

                vim.keymap.set("n", "q", function()
                    vim.api.nvim_win_close(0, true)
                end, { buffer = event.buf, desc = "Close list without navigating" })
            end,
        })
    end,

    register_luasnip_keymaps = function()
        local ls = require("luasnip")
        vim.keymap.set({ "i", "s" }, "<C-j>", function()
            ls.jump(1)
        end, { silent = true })
        vim.keymap.set({ "i", "s" }, "<C-k>", function()
            ls.jump(-1)
        end, { silent = true })
        vim.keymap.set({ "i", "s" }, "<C-e>", function()
            if ls.choice_active() then
                ls.change_choice(1)
            end
        end, { silent = true })
    end,

    register_telescope_keymaps = function()
        local builtin = require("telescope.builtin")

        nmap("<leader>pf", builtin.find_files, {})
        nmap("<leader>pg", builtin.git_files, {})
        nmap("<leader>ps", function()
            builtin.grep_string({ search = vim.fn.input("Grep > ") })
        end)
        nmap("<leader>pd", [[:cd <C-r>=fnameescape(expand("%:p:h"))<CR>]], { desc = "Edit cwd from current file directory" })
    end,

    register_fugitive_keymaps = function()
        nmap("<leader>gs", vim.cmd.Git)
        nmap("<leader>gp", vim.cmd.GitPush)
        nmap("<leader>gP", vim.cmd.GitPullRebase)
        nmap("<leader>gt", vim.cmd.GitPushOrigin)
    end,

    register_harpoon_keymaps = function()
        local mark = require("harpoon.mark")
        local ui = require("harpoon.ui")

        nmap("<leader>hx", mark.add_file)
        nmap("<leader>hn", ui.nav_next)
        nmap("<leader>hp", ui.nav_prev)
        nmap("<leader>hm", ui.toggle_quick_menu)
    end,

    register_lsp_keymaps = function()
        nmap("gD", vim.lsp.buf.declaration)
        nmap("gd", require("luiz.lsp").go_to_definition)
        nmap("K", vim.lsp.buf.hover)
        nmap("gi", vim.lsp.buf.implementation)
        nmap("gk", vim.lsp.buf.signature_help, { desc = "LSP signature help" })
        nmap("<space>wa", vim.lsp.buf.add_workspace_folder)
        nmap("<space>wr", vim.lsp.buf.remove_workspace_folder)
        nmap("<space>wl", function()
            print(vim.inspect(vim.lsp.buf.list_workspace_folders()))
        end)
        nmap("<space>D", vim.lsp.buf.type_definition)
        nmap("<space>rn", vim.lsp.buf.rename)
        nvmap("<space>ca", vim.lsp.buf.code_action)
        nmap("gr", vim.lsp.buf.references)
        nmap("<leader>cd", vim.diagnostic.open_float)
    end,

    register_formatting_keymap = function(format_current_buffer)
        nmap("<leader>f", format_current_buffer, { desc = "Format buffer" })
    end,

    register_undotree_keymaps = function()
        nmap("<leader>u", vim.cmd.UndotreeToggle)
    end,

    register_neogen_keymaps = function()
        local neogen = require("neogen")
        nmap("<leader>nf", function()
            neogen.generate({ type = "func" })
        end)

        nmap("<leader>nt", function()
            neogen.generate({ type = "type" })
        end)
    end,

    register_unified_keymaps = function()
        local navigation = require("unified.navigation")

        nmap("]h", navigation.next_hunk)
        nmap("[h", navigation.previous_hunk)
        nmap("<leader>gu", function() vim.cmd("Unified HEAD") end)
        for distance = 0, 9 do
            nmap("<leader>gu" .. distance, function()
                local revision = distance == 0
                    and "HEAD"
                    or "HEAD~" .. distance

                vim.cmd("Unified " .. revision)
            end)
        end

        nmap("<leader>gU", function()
            vim.cmd("Unified reset")
        end)
    end,

    register_trouble_keymaps = function()
        nmap("<leader>tt", function()
            vim.cmd("Trouble diagnostics toggle")
        end)

        nmap("]t", "<cmd>Trouble next jump=true<CR>", { desc = "Next Trouble item" })

        nmap("[t", "<cmd>Trouble prev jump=true<CR>", { desc = "Previous Trouble item" })
    end,

    register_nvim_tree_keymaps = function()
        nmap("<C-n>", function() require("nvim-tree.api").tree.toggle() end, { desc = "Toggle file tree" })
    end,

    register_nvim_tree_buffer_keymaps = function(bufnr)
        local api = require("nvim-tree.api")
        api.map.on_attach.default(bufnr)

        local function opts(desc)
            return { buffer = bufnr, nowait = true, silent = true, desc = "nvim-tree: " .. desc }
        end

        nmap("+", api.tree.change_root_to_node, opts("Enter Directory"))
        map({ "n", "x" }, "d", api.fs.trash, opts("Trash"))
        map({ "n", "x" }, "D", api.fs.remove, opts("Delete Permanently"))
    end,

    register_dap_keymaps = function()
        nmap("<leader>db", "<cmd> DapToggleBreakpoint <CR>")
        nmap("<leader>dr", "<cmd> DapContinue <CR>")
    end,

    register_cmake_tools_keymaps = function()
        nmap("<leader>mg", "<cmd>CMakeGenerate<CR>", { desc = "Configure CMake" })
        nmap("<leader>mB", "<cmd>CMakeSelectBuildTarget<CR>", { desc = "Select CMake build target" })
        nmap("<leader>mR", "<cmd>CMakeSelectLaunchTarget<CR>", { desc = "Select CMake run/debug target" })
        nmap("<leader>mb", ":CMakeBuild<CR>", { noremap = true, silent = true })
        nmap("<leader>mr", ":CMakeRun<CR>", { noremap = true, silent = true })
        nmap("<leader>md", ":CMakeDebug<CR>", { noremap = true, silent = true })
        nmap("<leader>mu", function()
            vim.api.nvim_cmd({
                cmd = "CMakeSelectCwd",
                args = { vim.fn.expand("%:p:h") },
                magic = { file = false, bar = false },
            }, {})
        end, { desc = "Update CMake cwd to current buffer directory" })
        nmap("<leader>mU", function()
            require("cmake-tools").select_build_dir({
                args = vim.fn.expand("%:p:h") .. "/out/${variant:buildType}"
            })
        end, { desc = "Update CMake build directory to current buffer directory" })
    end,

    create_cmp_mappings = function(request_completion)
        local cmp = require("cmp")
        local cmp_select = { behavior = cmp.SelectBehavior.Select }
        return {
            ["<C-p>"] = cmp.mapping.select_prev_item(cmp_select),
            ["<C-n>"] = cmp.mapping.select_next_item(cmp_select),
            ["<C-y>"] = cmp.mapping.confirm({ select = true }),
            ["<C-Space>"] = request_completion and cmp.mapping(request_completion, { "i" })
                or cmp.mapping.complete(),
        }
    end,
}
