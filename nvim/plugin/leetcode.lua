local go_header = { "//go:build ignore", "", "package main", "" }

local function prepare_go_buffer(buf)
	local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
	local has_code_section = false
	for _, line in ipairs(lines) do
		if line:match("^%s*package%s+") then
			return
		end
		if line:match("^// @leet start") then
			has_code_section = true
		end
	end
	if has_code_section then
		-- Keep the local package header outside the submitted @leet section.
		vim.api.nvim_buf_set_lines(buf, 0, 0, false, go_header)
	end
end

vim.api.nvim_create_autocmd("BufReadPost", {
	group = vim.api.nvim_create_augroup("leetcode_go_header", { clear = true }),
	pattern = vim.fn.stdpath("data") .. "/leetcode/*.go",
	callback = function(args)
		prepare_go_buffer(args.buf)
	end,
})

vim.api.nvim_create_user_command("Leet", function()
	vim.pack.add({
		{
			src = "https://github.com/nvim-lua/plenary.nvim",
		},
		{
			src = "https://github.com/MunifTanjim/nui.nvim",
		},
		{
			src = "https://github.com/kawre/leetcode.nvim",
		},
		{
			src = "https://github.com/nvim-treesitter/nvim-treesitter",
		},
	})

	-- The description renderer needs this parser before opening a question.
	if #vim.api.nvim_get_runtime_file("parser/html.so", true) == 0 then
		require("nvim-treesitter").install({ "html" }):wait(30000)
	end

	require("leetcode").setup({
		lang = "golang",
		injector = {
			golang = { before = go_header },
		},
		hooks = {
			question_enter = {
				function(question)
					if question.lang == "golang" then
						prepare_go_buffer(question.bufnr)
					end
				end,
			},
		},
	})

	vim.cmd("Leet")
end, {})
