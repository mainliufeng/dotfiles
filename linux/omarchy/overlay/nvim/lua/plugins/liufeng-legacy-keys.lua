local function pick(source, opts)
  return function() Snacks.picker.pick(source, opts and vim.deepcopy(opts) or {}) end
end

local function toggle_terminal(id)
  Snacks.terminal(nil, { count = id, win = { position = "float" } })
end

local function debug_call(method)
  return function() require("dap")[method]() end
end

local function go_debug()
  require("liufeng.go-debug").setup_debug_with_ui()
end

local function choose_debug_config()
  local dap = require("dap")
  local configs = dap.configurations[vim.bo.filetype] or {}
  if #configs == 0 then
    vim.notify("No debug configurations for " .. vim.bo.filetype, vim.log.levels.WARN)
    return
  end
  vim.ui.select(configs, { prompt = "Debug configurations", format_item = function(c) return c.name end },
    function(config) if config then dap.run(config) end end)
end

return {
  {
    "saghen/blink.cmp",
    opts = {
      keymap = {
        ["<C-j>"] = { "select_next", "fallback" },
        ["<C-k>"] = { "select_prev", "fallback" },
      },
    },
  },
  {
    "folke/snacks.nvim",
    keys = {
      { "<leader>e", false },
      { "<leader>;", pick("commands"), desc = "Search commands" },
      { "<leader>b", pick("git_branches"), desc = "Checkout Git branch" },
    },
    init = function()
      vim.api.nvim_create_autocmd("User", {
        pattern = "LazyVimKeymaps",
        callback = function()
          vim.keymap.set("n", ";", pick("commands"), { desc = "Search commands" })
          vim.keymap.set("n", "<C-\\>", function() toggle_terminal(vim.v.count1) end, { desc = "Toggle numbered terminal" })
          vim.keymap.set("i", "<C-\\>", function()
            vim.cmd.stopinsert()
            vim.schedule(function() toggle_terminal(1) end)
          end, { desc = "Toggle numbered terminal" })
          require("which-key").add({ { "<leader>G", group = "Git (legacy)" } })
        end,
      })
      vim.api.nvim_create_autocmd({ "TermOpen", "TermEnter" }, {
        callback = function(ev)
          local term = vim.b[ev.buf].snacks_terminal
          if not term then return end
          vim.keymap.set("t", "<C-\\>", function() toggle_terminal(term.id) end,
            { buffer = ev.buf, desc = "Hide numbered terminal" })
        end,
      })
    end,
  },
  {
    -- The old Space+e slot is Harpoon; Space+E and Ctrl+E/F3 still open the tree.
    "nvim-neo-tree/neo-tree.nvim",
    optional = true,
    keys = { { "<leader>e", false } },
  },
  {
    "neovim/nvim-lspconfig",
    opts = {
      servers = {
        ["*"] = {
          keys = {
            { "<c-k>", false, mode = "i" }, -- normal-mode gK still shows signature help
            { "gd", pick("lsp_definitions"), desc = "Definitions", has = "definition" },
            { "gD", pick("lsp_type_definitions"), desc = "Type definitions", has = "typeDefinition" },
            { "gi", pick("lsp_implementations"), desc = "Implementations", has = "implementation" },
            { "gI", pick("lsp_incoming_calls"), desc = "Incoming calls", has = "textDocument/prepareCallHierarchy" },
            { "gO", pick("lsp_outgoing_calls"), desc = "Outgoing calls", has = "textDocument/prepareCallHierarchy" },
            { "gr", pick("lsp_references"), desc = "References", has = "references", nowait = true },
            { "gh", function()
              local methods = {
                { "textDocument/definition", "lsp_definitions" },
                { "textDocument/references", "lsp_references" },
                { "textDocument/implementation", "lsp_implementations" },
              }
              local sources = {}
              for _, pair in ipairs(methods) do
                if #vim.lsp.get_clients({ bufnr = 0, method = pair[1] }) > 0 then
                  sources[#sources + 1] = pair[2]
                end
              end
              if #sources > 0 then
                Snacks.picker.pick({ title = "LSP Finder", multi = sources })
              else
                vim.notify("No LSP finder sources for this buffer", vim.log.levels.WARN)
              end
            end, desc = "LSP finder" },
            { "<C-p>", pick("lsp_symbols"), desc = "Document symbols", has = "documentSymbol" },
            { "<C-s>", pick("lsp_workspace_symbols"), desc = "Workspace symbols", has = "workspace/symbol" },
            { "ga", vim.lsp.buf.code_action, desc = "Code actions", mode = { "n", "x" }, has = "codeAction" },
            { "<leader>rn", vim.lsp.buf.rename, desc = "Rename symbol", has = "rename" },
          },
        },
      },
    },
  },
  {
    "ThePrimeagen/harpoon",
    branch = "harpoon2",
    commit = "87b1a3506211538f460786c23f98ec63ad9af4e5",
    dependencies = "nvim-lua/plenary.nvim",
    opts = {},
    keys = {
      { "<leader>e", function() local h = require("harpoon"); h.ui:toggle_quick_menu(h:list()) end, desc = "Harpoon menu" },
      { ",a", function() require("harpoon"):list():add() end, desc = "Harpoon add file" },
      { "U", function() require("harpoon"):list():select(1) end, desc = "Harpoon file 1" },
      { "I", function() require("harpoon"):list():select(2) end, desc = "Harpoon file 2" },
      { "O", function() require("harpoon"):list():select(3) end, desc = "Harpoon file 3" },
    },
  },
  {
    "tpope/vim-fugitive",
    commit = "3b753cf8c6a4dcde6edee8827d464ba9b8c4a6f0",
    config = function() require("liufeng.git-keys") end,
    keys = {
      { "<leader>Gs", "<cmd>Gst<cr>", desc = "Git status" },
      { "<leader>Gu", "<cmd>Gup<cr>", desc = "Git pull --rebase" },
      { "<leader>Gp", "<cmd>Gp<cr>", desc = "Git push" },
      { "<leader>Go", "<cmd>Gout<cr>", desc = "Last Git output" },
      { "<leader>Gd", "<cmd>Gd<cr>", desc = "Git diff" },
      { "<leader>Gl", "<cmd>Glg<cr>", desc = "Git log --stat" },
    },
  },
  {
    "mfussenegger/nvim-dap",
    commit = "45a69eba683a2c448dd9ecfc4de89511f0646b5f",
    dependencies = {
      { "leoluz/nvim-dap-go", commit = "b4421153ead5d726603b02743ea40cf26a51ed5f", opts = {} },
      { "rcarriga/nvim-dap-ui", commit = "1a66cabaa4a4da0be107d5eda6d57242f0fe7e49",
        dependencies = { "nvim-neotest/nvim-nio", commit = "21f5324bfac14e22ba26553caf69ec76ae8a7662" },
        config = function() require("liufeng.dap-ui") end },
    },
    keys = {
      { "<F4>", function() require("dapui").toggle() end, desc = "Debug UI" },
      { "<F5>", debug_call("continue"), desc = "Debug continue" },
      { "<F6>", go_debug, desc = "Interactive Go debug" },
      { "<F10>", debug_call("step_over"), desc = "Debug step over" },
      { "<F11>", debug_call("step_into"), desc = "Debug step into" },
      { "<F12>", debug_call("step_out"), desc = "Debug step out" },
      { "<leader>dc", debug_call("continue"), desc = "Debug continue" },
      { "<leader>du", function() require("dapui").toggle() end, desc = "Debug UI" },
      { "<leader>di", go_debug, desc = "Interactive Go debug" },
      { "<leader>db", debug_call("toggle_breakpoint"), desc = "Toggle breakpoint" },
      { "<leader>dB", function()
        vim.ui.input({ prompt = "Breakpoint condition: " }, function(condition)
          if condition and condition ~= "" then require("dap").set_breakpoint(condition) end
        end)
      end, desc = "Conditional breakpoint" },
      { "<leader>ds", choose_debug_config, desc = "Debug configurations" },
      { "<leader>dr", debug_call("run_last"), desc = "Re-run last debug configuration" },
      { "<leader>dt", debug_call("terminate"), desc = "Terminate debug session" },
    },
  },
}
