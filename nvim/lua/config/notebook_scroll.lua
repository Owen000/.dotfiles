local M = {}

function M.setup()
  local scroll = require("neoscroll.scroll")
  local step = scroll.scroll_one_line
  local bounds

  scroll.scroll_one_line = function(self, lines, scroll_window, scroll_cursor)
    if not bounds then
      return step(self, lines, scroll_window, scroll_cursor)
    end

    local win, buf = bounds.win, bounds.buf
    local cells = package.loaded["jupynvim.notebook.cellmode"]
    if not vim.api.nvim_win_is_valid(win)
      or vim.api.nvim_win_get_buf(win) ~= buf
      or cells.is_command(buf) then
      return false
    end

    local range = cells.ranges(buf)[bounds.idx]
    if not range then return false end
    local lo, hi = range.start + 1, range.stop
    if bounds.output then
      if not range.out_sep or not range.out_stop then return false end
      lo, hi = range.out_sep + 2, range.out_stop
    end

    local before = vim.api.nvim_win_get_cursor(win)[1]
    if before < lo or before > hi then return false end
    local function at_edge(line)
      return (lines > 0 and line >= hi) or (lines < 0 and line <= lo)
    end
    if self.opts.move_cursor and at_edge(before) then return false end

    local view = vim.api.nvim_win_call(win, vim.fn.winsaveview)
    local success = step(self, lines, scroll_window, scroll_cursor)
    local after = vim.api.nvim_win_get_cursor(win)
    if after[1] < lo or after[1] > hi then
      view.lnum = math.max(lo, math.min(hi, after[1]))
      view.col = after[2]
      vim.api.nvim_win_call(win, function() vim.fn.winrestview(view) end)
      return false
    end
    return success and not (self.opts.move_cursor and at_edge(after[1]))
  end

  require("neoscroll").setup({
    pre_hook = function()
      bounds = nil
      local notebooks = package.loaded["jupynvim.notebook"]
      local cells = package.loaded["jupynvim.notebook.cellmode"]
      local win = scroll.opts.winid
      if win == 0 then win = vim.api.nvim_get_current_win() end
      local buf = vim.api.nvim_win_get_buf(win)
      if not notebooks or not cells or not notebooks.get(buf) or cells.is_command(buf) then return end

      local line = vim.api.nvim_win_get_cursor(win)[1]
      local idx, range = cells.cell_idx_at(buf, line)
      bounds = {
        win = win,
        buf = buf,
        idx = idx,
        output = range.out_sep ~= nil and line > range.out_sep + 1,
      }
    end,
    post_hook = function() bounds = nil end,
  })
end

return M
