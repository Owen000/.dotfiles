vim.api.nvim_create_autocmd({ "BufReadCmd", "BufNewFile" }, {
  group = vim.api.nvim_create_augroup("jupynvim_lazy", { clear = true }),
  pattern = "*.ipynb",
  callback = function(args)
    vim.api.nvim_clear_autocmds({ group = "jupynvim_lazy" })
    vim.pack.add({
      { src = "https://github.com/sheng-tse/jupynvim", version = vim.version.range("*") },
    })
    require("jupynvim").setup({})
    vim.keymap.set("n", "<leader>jc", "<cmd>JupynvimRunCell<CR>", {desc = "Run Jupyter Cell"})
    vim.api.nvim_exec_autocmds(args.event, {
      group = "JupynvimDispatch",
      buffer = args.buf,
      modeline = false,
    })
  end,
})
