local codex

local function setup_toggleterm()
	if codex then
		return
	end

	vim.pack.add({
		{ src = "https://github.com/akinsho/toggleterm.nvim" },
	})

	require("toggleterm").setup({
		open_mapping = [[<C-\>]],
	})

	codex = require("toggleterm.terminal").Terminal:new({
		cmd = "codex --yolo",
		display_name = "Codex",
		direction = "vertical",
		hidden = true,
		on_open = function(term)
			vim.cmd("wincmd L")
			vim.api.nvim_win_set_width(term.window, math.floor(vim.o.columns * 0.4))
		end,
	})

	function _G.set_terminal_keymaps()
		local opts = { buffer = 0 }
		vim.keymap.set("t", "<C-n>", [[<C-\><C-n>]], opts)
	end

	vim.cmd("autocmd! TermOpen term://*toggleterm#* lua set_terminal_keymaps()")
end

vim.api.nvim_create_autocmd({ "BufReadPost", "BufNewFile" }, {
	once = true,
	callback = setup_toggleterm,
})

local function toggle_codex()
	setup_toggleterm()
	codex:toggle()
end

for _, key in ipairs({ "<C-/>", "<C-_>" }) do
	vim.keymap.set({ "n", "i", "t" }, key, toggle_codex, { silent = true, desc = "Toggle Codex sidebar" })
end
