local docs = { "go", "html", "http", "lua~5.1" }
local loaded = false

-- Link under the cursor: its footnote number and the symbol its text names,
-- e.g. "Split", "Builder.Grow", "string.format" or "2.5.4".
---@return string? number, string? symbol
local function link_under_cursor()
	local line = vim.api.nvim_get_current_line()
	-- Footer line: "  10. local://lua~5.1/index#index#..."
	local footer = line:match("^%s+(%d+)%. %S+://")
	if footer then
		return footer, nil
	end

	local col = vim.api.nvim_win_get_cursor(0)[2] + 1
	local number, text
	for from, n, label, to in line:gmatch("()%[(%d+)%]([^%[]*)()") do
		if col >= from and col < to then
			number, text = n, vim.trim(label):gsub("`", "")
		end
	end
	if not text then
		return nil, vim.fn.expand("<cword>")
	end

	local receiver, method = text:match("^func %([^)]-%*?([%w_]+)%) ([%w_]+)")
	if receiver then
		return number, receiver .. "." .. method
	end
	local symbol = text:match("^func ([%w_]+)") or text:match("^type ([%w_]+)") or text:match("^[^%w_]*([%w_.:]+)")
	return number, symbol and (symbol:gsub("[.:]+$", ""))
end

-- Target of footnote N from the "References" list at the end of the page.
local function footnote_target(number)
	local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
	for i = #lines, 1, -1 do
		local target = lines[i]:match("^%s+" .. number .. "%. (%S.*)$")
		if target then
			return target
		end
		if lines[i] == "References" then
			return nil
		end
	end
end

local link_ns = vim.api.nvim_create_namespace("apidocs_links")

vim.api.nvim_set_hl(0, "ApidocsBorder", { default = true, link = "Special" })

---@param lines string[] buffer lines
---@param first integer 1-based row of the "Example" line
local function box_example(buf, ns, lines, first)
	local last, in_fence, fences = nil, false, 0
	for row = first + 1, #lines do
		local line = lines[row]
		if line:match("^```") then
			in_fence = not in_fence
			if not in_fence then
				fences, last = fences + 1, row
			end
		elseif not in_fence and line ~= "" then
			if fences > 0 and line ~= "Output:" then
				break
			elseif fences == 0 and line:gsub("\194\160", " "):match("^    Example") then
				break
			end
		end
	end
	if not last then
		return
	end

	local width = 78
	for row = first + 1, last do
		width = math.max(width, vim.fn.strdisplaywidth(lines[row]))
	end
	local right = width + 3 -- window column of the right border
	local title = vim.trim((lines[first]:gsub("\194\160", " ")))

	vim.api.nvim_buf_set_extmark(buf, ns, first - 1, 0, {
		virt_text = {
			{ "╭─ ", "ApidocsBorder" },
			{ title, "Title" },
			{ " " .. ("─"):rep(right - 4 - vim.fn.strdisplaywidth(title)) .. "╮", "ApidocsBorder" },
		},
		virt_text_pos = "overlay",
	})
	for row = first + 1, last do
		vim.api.nvim_buf_set_extmark(buf, ns, row - 1, 0, {
			virt_text = { { "│ ", "ApidocsBorder" } },
			virt_text_pos = "inline",
			right_gravity = false,
		})
		vim.api.nvim_buf_set_extmark(buf, ns, row - 1, 0, {
			virt_text = { { "│", "ApidocsBorder" } },
			virt_text_win_col = right,
		})
	end
	local bottom = last - 1
	while bottom > first and lines[bottom] == "" do
		bottom = bottom - 1
	end
	vim.api.nvim_buf_set_extmark(buf, ns, bottom - 1, 0, {
		virt_lines = { { { "╰" .. ("─"):rep(right - 1) .. "╯", "ApidocsBorder" } } },
	})
end

local function decorate_doc(buf)
	vim.api.nvim_buf_clear_namespace(buf, link_ns, 0, -1)
	local breadcrumb = vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] or ""
	if vim.startswith(breadcrumb, "> ") then
		vim.api.nvim_buf_set_extmark(buf, link_ns, 0, 0, { end_col = 2, conceal = "" })
		vim.api.nvim_buf_set_extmark(buf, link_ns, 0, 2, { end_col = #breadcrumb, hl_group = "Comment", priority = 200 })
	end
	local function highlight_line(row, line, hl)
		vim.api.nvim_buf_set_extmark(buf, link_ns, row - 1, 0, { end_col = #line, hl_group = hl, priority = 200 })
	end

	local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
	local modifiable = vim.bo[buf].modifiable
	vim.bo[buf].modifiable = true
	for row = 3, #lines do
		if lines[row]:match("^```.") and lines[row - 1] == "" and lines[row - 2] == "Output:" then
			lines[row] = "```"
			vim.api.nvim_buf_set_lines(buf, row - 1, row, false, { "```" })
		end
	end
	vim.bo[buf].modifiable = modifiable
	vim.bo[buf].modified = false

	local keyword = (lines[3] or ""):match("^%s*(%a+) ")
	if
		(keyword == "func" or keyword == "type")
		and lines[4] == ""
		and (lines[5] or ""):match("^`" .. keyword .. " .+`$")
	then
		vim.api.nvim_buf_set_extmark(buf, link_ns, 2, 0, { end_row = 3, conceal_lines = "" })
	end

	local in_fence = false
	for row, line in ipairs(lines) do
		if line:match("^```") then
			in_fence = not in_fence
			if not in_fence and lines[row - 1] == "" then
				vim.api.nvim_buf_set_extmark(buf, link_ns, row - 2, 0, { conceal_lines = "" })
			end
		elseif line:match("^References$") then
			break
		elseif not in_fence and (line == "Code:" or line == "Output:") then
			highlight_line(row, line, "Comment")
		elseif not in_fence and line:gsub("\194\160", " "):match("^    Example") then
			box_example(buf, link_ns, lines, row)
		elseif not in_fence then
			local bullet = line:find("•", 1, true)
			for from, to in line:gmatch("()%[%d+%]()") do
				local rest = line:sub(to)
				local label
				if bullet and not rest:find("%[%d+%]") then
					label = rest:gsub("%s+$", "")
				else
					label = (rest:match("^[^%s%[%]]+") or ""):gsub("[.,;:)]+$", "")
				end
				if label ~= "" and not line:sub(from - 1, from - 1):match("[%w_%]]") then
					vim.api.nvim_buf_set_extmark(buf, link_ns, row - 1, from - 1, { end_col = to - 1, conceal = "" })
					vim.api.nvim_buf_set_extmark(buf, link_ns, row - 1, to - 1, {
						end_col = to - 1 + #label,
						hl_group = "@markup.link.label",
						priority = 200,
					})
				end
			end
		end
	end
end

local docset_cache = {}

local function docset_entries(source)
	local dir = require("apidocs").data_folder() .. source
	local stat = vim.uv.fs_stat(dir)
	local cached = docset_cache[source]
	if cached and stat and cached.mtime == stat.mtime.sec then
		return cached.entries
	end

	local filename_to_display = require("apidocs.common").filename_to_display
	local icon, icon_hl = "", nil
	local has_icons, devicons = pcall(require, "nvim-web-devicons")
	if has_icons then
		icon, icon_hl = devicons.get_icon_by_filetype(vim.split(source, "~")[1], { default = true })
	end

	local entries = {}
	for file in vim.fs.dir(dir) do
		if vim.endswith(file, ".html.md") then
			local name = filename_to_display(file)
			table.insert(entries, {
				value = dir .. "/" .. file,
				ordinal = source .. " " .. name,
				source = source,
				name = name,
				icon = icon,
				icon_hl = icon_hl,
			})
		end
	end
	docset_cache[source] = { mtime = stat and stat.mtime.sec, entries = entries }
	return entries
end

local max_rows = 250

---@param entries table[] entries from docset_entries()
---@param prompt string
---@return table[] best matches, best first
local function best_matches(entries, prompt)
	if prompt == "" then
		return vim.list_slice(entries, 1, max_rows)
	end
	local fzy = require("telescope.algos.fzy")
	local matched, scores = {}, {}
	for _, entry in ipairs(entries) do
		if fzy.has_match(prompt, entry.ordinal) then
			matched[#matched + 1] = entry
			scores[entry] = fzy.score(prompt, entry.ordinal)
		end
	end
	table.sort(matched, function(a, b)
		if scores[a] ~= scores[b] then
			return scores[a] > scores[b]
		end
		return a.ordinal < b.ordinal
	end)
	return vim.list_slice(matched, 1, max_rows)
end

-- Telescope picker over the entry files of the installed docsets.
---@param sources? string[] docsets to list, all when nil
---@param default_text? string initial prompt
local function pick_docs(sources, default_text)
	local apidocs = require("apidocs")
	local common = require("apidocs.common")
	local actions = require("telescope.actions")
	local action_state = require("telescope.actions.state")
	local fzy = require("telescope.algos.fzy")
	local results = {}
	for source, type in vim.fs.dir(apidocs.data_folder()) do
		if type == "directory" and (not sources or vim.tbl_contains(sources, source)) then
			vim.list_extend(results, docset_entries(source))
		end
	end

	local displayer = require("telescope.pickers.entry_display").create({
		separator = " ",
		items = { { width = 2 }, { width = 8 }, { remaining = true } },
	})

	require("telescope.pickers")
		.new({
			prompt_title = "API docs",
			default_text = default_text,
			layout_strategy = "horizontal",
			layout_config = { width = 0.9, height = 0.85, preview_width = 0.6 },
		}, {
			finder = require("telescope.finders").new_dynamic({
				fn = function(prompt)
					return best_matches(results, prompt)
				end,
				entry_maker = function(doc)
					doc.display = doc.display
						or function()
							return displayer({
								{ doc.icon, doc.icon_hl },
								{ doc.source, "Comment" },
								{ doc.name, "@markup.link.label" },
							})
						end
					return doc
				end,
			}),
			-- best_matches() already ranked the rows: keep its order.
			sorter = require("telescope.sorters").Sorter:new({
				scoring_function = function(_, _, _, entry)
					return entry.index
				end,
				highlighter = function(_, prompt, display)
					return fzy.positions(prompt, display)
				end,
			}),
			previewer = require("telescope.previewers").new_buffer_previewer({
				title = "Doc",
				get_buffer_by_name = function(_, entry)
					return entry.value
				end,
				define_preview = function(self, entry)
					if self.state.bufname ~= entry.value then
						common.load_doc_in_buffer(self.state.bufnr, entry.value)
						decorate_doc(self.state.bufnr)
					end
					vim.wo[self.state.winid].conceallevel = 2
					vim.wo[self.state.winid].concealcursor = "nc"
					vim.wo[self.state.winid].wrap = false
				end,
			}),
			attach_mappings = function(prompt_bufnr)
				actions.select_default:replace(function()
					local entry = action_state.get_selected_entry()
					actions.close(prompt_bufnr)
					if entry then
						vim.cmd.stopinsert()
						vim.schedule(function()
							common.open_doc_in_new_window(entry.value)
						end)
					end
				end)
				return true
			end,
		})
		:find()
end

local follow_link

local function leave_doc_window()
	local candidates = { vim.fn.win_getid(vim.fn.winnr("#")) }
	vim.list_extend(candidates, vim.api.nvim_tabpage_list_wins(0))
	for _, win in ipairs(candidates) do
		if win ~= 0 and vim.api.nvim_win_get_config(win).relative == "" and not vim.wo[win].winfixbuf then
			return vim.api.nvim_set_current_win(win)
		end
	end
	vim.cmd("leftabove vnew")
end

local function mark_doc(path, prev)
	vim.b.apidocs_path = path
	vim.bo.buftype = "nofile"
	local buf = vim.api.nvim_get_current_buf()
	decorate_doc(buf)
	vim.schedule(function()
		if vim.api.nvim_buf_is_valid(buf) then
			require("render-markdown").render({ buf = buf })
		end
	end)
	for _, key in ipairs({ "<CR>", "<C-]>" }) do
		vim.keymap.set("n", key, follow_link, { buffer = true, desc = "Follow Apidocs link" })
	end
	for i = 1, 9 do
		vim.keymap.set("n", "<leader>" .. i, function()
			leave_doc_window()
			require("bufferline").go_to(i, true)
		end, { buffer = true, desc = "Go to buffer " .. i })
	end
	vim.keymap.set("n", "<leader>$", function()
		leave_doc_window()
		require("bufferline").go_to(-1, true)
	end, { buffer = true, desc = "Go to last buffer" })
	for _, key in ipairs({ "<BS>", "<C-[>" }) do
		vim.keymap.set("n", key, function()
			if prev and vim.api.nvim_buf_is_valid(prev) then
				vim.wo.winfixbuf = false
				vim.api.nvim_win_set_buf(0, prev)
				vim.wo.winfixbuf = true
			end
		end, { buffer = true, desc = "Previous Apidocs page" })
	end
end

local function open_in_window(path)
	local prev = vim.api.nvim_get_current_buf()
	vim.bo[prev].bufhidden = "hide"
	vim.wo.winfixbuf = false
	require("apidocs").open_doc_in_cur_window(path)
	vim.wo.winfixbuf = true
	vim.bo.buflisted = false
	mark_doc(path, prev)
end

local function open_local(target)
	target = target:gsub("^local://", ""):gsub("\t%+.*$", "")
	local parts = vim.split(target, "#", { plain = true })
	local file, section = target, nil
	if #parts >= 3 then
		section = table.remove(parts)
		file = table.concat(parts, "#")
	end

	local path = require("apidocs").data_folder() .. file .. ".html.md"
	if vim.fn.filereadable(path) == 0 then
		return vim.notify("Apidocs: no page for " .. target, vim.log.levels.WARN)
	end
	if path ~= vim.b.apidocs_path then
		open_in_window(path)
	end
	if section then
		vim.cmd("normal! m'gg")
		if vim.fn.search("\\V" .. vim.fn.escape(section, "\\/"), "W") > 0 then
			vim.cmd("normal! zt")
		end
	end
end

follow_link = function()
	local dir, file = vim.b.apidocs_path:match("^(.*)/([^/]+)$")
	local page = vim.split(file:gsub("%.html%.md$", ""), "#", { plain = true })[2]
	local number, symbol = link_under_cursor()
	local target = number and footnote_target(number)
	if target and not symbol then
		symbol = target:match("^file://%S+#([%w_.:%-]+)$")
	end

	if symbol and symbol ~= "" then
		for name in vim.fs.dir(dir) do
			local parts = vim.split(name:gsub("%.html%.md$", ""), "#", { plain = true })
			if parts[2] == page and (parts[3] == symbol or parts[3] == "pdf-" .. symbol) then
				return open_in_window(dir .. "/" .. name)
			end
		end
	end

	if target and vim.startswith(target, "local://") then
		open_local(target)
	elseif target and target:match("^https?://") then
		vim.ui.open(target)
	elseif symbol and symbol ~= "" then
		pick_docs({ vim.fs.basename(dir) }, symbol)
	end
end

local function setup_apidocs()
	if loaded then
		return
	end
	loaded = true

	vim.pack.add({
		{ src = "https://github.com/nvim-lua/plenary.nvim" },
		{ src = "https://github.com/nvim-tree/nvim-web-devicons" },
		{ src = "https://github.com/nvim-telescope/telescope.nvim" },
		{ src = "https://github.com/nvim-treesitter/nvim-treesitter" },
		{ src = "https://github.com/emmanueltouzery/apidocs.nvim" },
		{ src = "https://github.com/MeanderingProgrammer/render-markdown.nvim" },
	})

	for _, parser in ipairs({ "html", "markdown_inline" }) do
		if #vim.api.nvim_get_runtime_file("parser/" .. parser .. ".so", true) == 0 then
			require("nvim-treesitter").install({ parser }):wait(30000)
		end
	end

	require("render-markdown").setup({
		sign = { enabled = false },
		quote = { enabled = false },
		code = { width = "block", min_width = 78, language = false },
		anti_conceal = { enabled = false },
		win_options = { concealcursor = { rendered = "nvic" } },
		render_modes = true,
		ignore = function(buf)
			return vim.api.nvim_buf_get_name(buf) ~= "" or vim.bo[buf].buftype ~= ""
		end,
	})

	local apidocs = require("apidocs")
	apidocs.setup({ picker = "telescope" })

	local common = require("apidocs.common")
	local open_doc = common.open_doc_in_new_window
	common.open_doc_in_new_window = function(path)
		local name = vim.split(vim.fs.basename(path), "#", { plain = true })[1]
		for _, buf in ipairs(vim.api.nvim_list_bufs()) do
			if vim.b[buf].apidocs_path and vim.fs.basename(vim.api.nvim_buf_get_name(buf)) == name then
				local win = vim.fn.bufwinid(buf)
				if win == -1 then
					vim.api.nvim_buf_delete(buf, { force = true })
				elseif vim.b[buf].apidocs_path == path then
					return vim.api.nvim_set_current_win(win)
				else
					vim.api.nvim_buf_set_name(buf, "apidocs://" .. vim.b[buf].apidocs_path)
				end
			end
		end

		local splitright = vim.o.splitright
		vim.o.splitright = true
		local ok, err = pcall(open_doc, path)
		vim.o.splitright = splitright
		if not ok then
			error(err, 0)
		end
		mark_doc(path)
	end

	vim.api.nvim_create_user_command("ApidocsOpen", function()
		pick_docs()
	end, {})

	for _, doc in ipairs(docs) do
		if vim.fn.isdirectory(apidocs.data_folder() .. doc) == 0 then
			apidocs.ensure_install(docs)
			break
		end
	end
end

for _, name in ipairs({ "ApidocsOpen", "ApidocsSearch", "ApidocsInstall", "ApidocsUninstall" }) do
	vim.api.nvim_create_user_command(name, function(opts)
		setup_apidocs()
		vim.cmd(name .. " " .. opts.args)
	end, {
		nargs = "*",
		force = true,
	})
end

local function filetype_sources()
	local ft = vim.bo.filetype
	local sources = {}
	for name, type in vim.fs.dir(require("apidocs").data_folder()) do
		if type == "directory" and (name == ft or vim.startswith(name, ft .. "~")) then
			table.insert(sources, name)
		end
	end
	return #sources > 0 and sources or nil
end

vim.keymap.set("n", "<leader>ho", function()
	setup_apidocs()
	pick_docs(filetype_sources())
end, { desc = "Open Apidocs for filetype" })
vim.keymap.set("n", "<leader>hs", function()
	setup_apidocs()
	require("apidocs").apidocs_search({ restrict_sources = filetype_sources() })
end, { desc = "Grep Apidocs for filetype" })
vim.keymap.set("n", "<leader>ha", "<cmd>ApidocsOpen<cr>", { desc = "Open all Apidocs" })
vim.keymap.set("n", "<leader>hi", "<cmd>ApidocsInstall<cr>", { desc = "Install Apidocs" })
vim.keymap.set("n", "<leader>hd", ":ApidocsUninstall ", { desc = "Uninstall Apidocs" })
