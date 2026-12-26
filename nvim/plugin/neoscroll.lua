vim.api.nvim_create_autocmd({ "BufReadPost", "BufNewFile", "FileType" }, {
	once = true,
	callback = function()
		vim.pack.add({
			{ src = "https://github.com/karb94/neoscroll.nvim" },
		})

		require("config.notebook_scroll").setup()
	end,
})
