-- Small compatibility layer for Omarchy's bundled LazyVim; no new plugins.
local function fill_personal_keys()
  local function set(mode, lhs, rhs, desc, stock_desc)
    -- A user's local mappings registered by LazyVim's keymaps.lua take precedence.
    local existing = vim.fn.maparg(lhs, mode, false, true)
    if next(existing) == nil or (stock_desc and existing.desc == stock_desc) then
      vim.keymap.set(mode, lhs, rhs, { desc = desc })
    end
  end

  -- Preserve the old text search without shadowing LazyVim's longer Git keys.
  vim.keymap.set("n", "<Space>g", LazyVim.pick("live_grep"), { desc = "Grep project text" })
  set("n", "<C-f>", function()
    Snacks.picker.files({ hidden = true, ignored = true })
  end, "Find all files", "Scroll Forward")
  set("n", "<C-b>", function()
    Snacks.picker.buffers()
  end, "Pick buffer", "Scroll Backward")
  set("n", "<C-e>", "<cmd>Neotree reveal=true toggle<cr>", "Reveal file in tree")
  set("n", "<F3>", "<cmd>Neotree reveal=true position=left toggle<cr>", "Toggle left file tree")
  set("i", "jk", "<Esc>", "Exit insert mode")
  set("i", "kj", "<Esc>", "Exit insert mode")
  set("n", "<leader>cp", function()
    local path = vim.api.nvim_buf_get_name(0)
    if path == "" or vim.bo.buftype ~= "" then
      vim.notify("No file path for current buffer", vim.log.levels.WARN)
      return
    end
    vim.fn.setreg("+", path)
    vim.notify("Copied file path")
  end, "Copy file path")
end

return {
  {
    "nvim-neo-tree/neo-tree.nvim",
    optional = true,
    init = function()
      vim.api.nvim_create_autocmd("User", {
        pattern = "LazyVimKeymaps",
        callback = fill_personal_keys,
      })
    end,
    opts = {
      filesystem = {
        window = {
          mappings = {
            ["o"] = "open",
            ["oc"] = false,
            ["od"] = false,
            ["og"] = false,
            ["om"] = false,
            ["on"] = false,
            ["os"] = false,
            ["ot"] = false,
          },
        },
      },
    },
  },
}
