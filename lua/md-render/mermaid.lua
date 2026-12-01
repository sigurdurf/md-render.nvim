--- Mermaid diagrams: ```mermaid blocks are piped through an external text renderer
--- (mermaid-ascii by default) and the result replaces the block, like a wide table.
--- Rendering runs asynchronously and is cached by diagram text; the buffer is
--- re-rendered once the output arrives.
local D = require("md-render.draw")

local M = {}

---@type table<string, {pending?: boolean, lines?: string[], width?: integer, err?: string}>
local cache = {}

function M.clear_cache()
  cache = {}
end

--- Where `go install` puts binaries, for when Neovim runs without the shell's PATH (GUIs).
local function go_bin(name)
  local dirs = {}
  if vim.env.GOBIN and vim.env.GOBIN ~= "" then
    dirs[#dirs + 1] = vim.env.GOBIN
  end
  for _, p in ipairs(vim.split(vim.env.GOPATH or "", ":", { trimempty = true })) do
    dirs[#dirs + 1] = p .. "/bin"
  end
  dirs[#dirs + 1] = vim.fn.expand("~/go/bin")
  for _, d in ipairs(dirs) do
    local path = d .. "/" .. name
    if vim.fn.executable(path) == 1 then
      return path
    end
  end
end

local function command(opts)
  local cmd = opts.mermaid.command
  if type(cmd) == "string" then
    cmd = { cmd }
  end
  if cmd and cmd[1] and not cmd[1]:find("/", 1, true) and vim.fn.executable(cmd[1]) ~= 1 then
    local found = go_bin(cmd[1])
    if found then
      cmd = vim.list_extend({ found }, cmd, 2)
    end
  end
  return cmd
end

function M.available(opts)
  local m = opts.mermaid
  if not m or not m.enabled then
    return false
  end
  local cmd = command(opts)
  return cmd and cmd[1] and vim.fn.executable(cmd[1]) == 1
end

local function parse(stdout)
  local out = (stdout or ""):gsub("\27%[[%d;]*m", ""):gsub("\r", "")
  local lines = vim.split(out, "\n", { plain = true })
  while #lines > 0 and lines[#lines]:match("^%s*$") do
    lines[#lines] = nil
  end
  while #lines > 0 and lines[1]:match("^%s*$") do
    table.remove(lines, 1)
  end
  local width = 0
  for i, l in ipairs(lines) do
    lines[i] = l:gsub("%s+$", "")
    width = math.max(width, vim.fn.strdisplaywidth(lines[i]))
  end
  return lines, width
end

--- Cached render result for `text`, starting a render if there is none yet.
---@return {pending?: boolean, lines?: string[], width?: integer, err?: string}
function M.get(opts, text)
  local cmd = command(opts)
  local key = table.concat(cmd, "\0") .. "\0\0" .. text
  local entry = cache[key]
  if entry then
    return entry
  end
  entry = { pending = true }
  cache[key] = entry
  local ok, err = pcall(vim.system, cmd, { stdin = text, text = true, timeout = opts.mermaid.timeout or 5000 }, vim.schedule_wrap(function(res)
    entry.pending = nil
    if res.code == 0 and res.stdout and res.stdout:match("%S") then
      entry.lines, entry.width = parse(res.stdout)
    else
      entry.err = vim.trim((res.stderr or "") ~= "" and res.stderr or ("exit code " .. tostring(res.code)))
    end
    require("md-render").refresh()
  end))
  if not ok then
    entry.pending = nil
    entry.err = tostring(err)
  end
  return entry
end

-- box-drawing, block elements and arrows are drawn as the diagram's lines;
-- everything else (node labels, messages) as text
local function is_line_char(ch)
  local cp = vim.fn.char2nr(ch)
  return (cp >= 0x2190 and cp <= 0x21FF) -- arrows
    or (cp >= 0x2500 and cp <= 0x25FF) -- box drawing, blocks, geometric shapes (►▼)
end

local function chunks_for(line, indent)
  local chunks = { { indent } }
  local cur, cur_hl = {}, nil
  for _, ch in ipairs(vim.fn.split(line, "\\zs")) do
    local hl = is_line_char(ch) and "MdRenderMermaid" or "MdRenderMermaidText"
    if hl ~= cur_hl and #cur > 0 then
      chunks[#chunks + 1] = { table.concat(cur), cur_hl }
      cur = {}
    end
    cur_hl = hl
    cur[#cur + 1] = ch
  end
  if #cur > 0 then
    chunks[#chunks + 1] = { table.concat(cur), cur_hl }
  end
  return chunks
end

--- Try to replace the mermaid block [sr, er] with its rendered diagram.
---@return boolean drawn true when the diagram (or the revealed source) took the block's place
---@return string? status short note for the code label when the diagram isn't shown
function M.render(ctx, sr, er, text, indent_col)
  local entry = M.get(ctx.opts, text)
  if entry.pending then
    return false, "rendering…"
  end
  if entry.err or not entry.lines or #entry.lines == 0 then
    return false, "error"
  end
  local indent = string.rep(" ", vim.fn.strdisplaywidth(ctx.lines[sr + 1]:sub(1, indent_col)))
  if #indent + entry.width > ctx.win_width then
    return false, "too wide · :MdRender preview"
  end

  local below = er + 1 < #ctx.lines and er + 1 or nil
  local above = sr > 0 and sr - 1 or nil
  if not (below or above) then
    return false
  end
  if ctx.cursor_row and ctx.cursor_row >= sr and ctx.cursor_row <= er then
    -- cursor on the (otherwise hidden) source: show it, like insert mode
    ctx.hidden_ranges[#ctx.hidden_ranges + 1] = { sr, er, revealed = true }
    return false
  end

  local lines = {}
  for _, l in ipairs(entry.lines) do
    lines[#lines + 1] = chunks_for(l, indent)
  end
  for row = sr, er do
    D.mark(ctx, row, 0, { conceal_lines = "" })
  end
  D.mark(ctx, below or above, 0, { virt_lines = lines, virt_lines_above = below ~= nil })
  ctx.hidden_ranges[#ctx.hidden_ranges + 1] = { sr, er }
  return true
end

--- The ```mermaid block around the cursor: its first and last code rows (0-based) and text.
local function block_at_cursor(buf)
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local cur = vim.api.nvim_win_get_cursor(0)[1]
  local open_row, fence
  for i = cur, 1, -1 do
    local f = lines[i]:match("^%s*(```+)%s*mermaid") or lines[i]:match("^%s*(~~~+)%s*mermaid")
    if f then
      open_row, fence = i, f
      break
    end
    -- another fence above the cursor (the cursor's own line may be the closing fence)
    if i < cur and (lines[i]:match("^%s*```") or lines[i]:match("^%s*~~~")) then
      return nil
    end
  end
  if not open_row then
    return nil
  end
  for i = open_row + 1, #lines do
    if lines[i]:match("^%s*" .. vim.pesc(fence:sub(1, 1)):rep(#fence) .. "%s*$") then
      if cur > i then
        return nil
      end
      return table.concat(lines, "\n", open_row + 1, i - 1) .. "\n"
    end
  end
end

--- Open the diagram under the cursor in a float without wrapping, for diagrams too
--- wide to show inline (scroll sideways with zl / zh / zL / zH or the mouse).
function M.preview(opts)
  local text = block_at_cursor(vim.api.nvim_get_current_buf())
  if not text then
    vim.notify("MdRender: cursor is not in a ```mermaid block", vim.log.levels.WARN)
    return
  end
  if not (opts.mermaid and opts.mermaid.enabled) or not M.available(opts) then
    local cmd = command(opts)
    vim.notify("MdRender: mermaid renderer not found: " .. tostring(cmd and cmd[1]), vim.log.levels.ERROR)
    return
  end
  local entry = M.get(opts, text)
  vim.wait((opts.mermaid.timeout or 5000) + 500, function()
    return not entry.pending
  end, 20)
  if entry.pending or entry.err or not entry.lines then
    vim.notify("MdRender: mermaid render failed: " .. (entry.err or "timed out"), vim.log.levels.ERROR)
    return
  end

  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, entry.lines)
  vim.bo[buf].modifiable = false
  vim.bo[buf].bufhidden = "wipe"
  local ns = vim.api.nvim_create_namespace("md-render-mermaid-preview")
  for row, line in ipairs(entry.lines) do
    local col = 0
    for _, ch in ipairs(vim.fn.split(line, "\\zs")) do
      if is_line_char(ch) then
        vim.api.nvim_buf_set_extmark(buf, ns, row - 1, col, { end_col = col + #ch, hl_group = "MdRenderMermaid" })
      end
      col = col + #ch
    end
  end

  local width = math.min(entry.width, vim.o.columns - 4)
  local height = math.min(#entry.lines, vim.o.lines - 4)
  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    width = math.max(width, 20),
    height = math.max(height, 1),
    row = math.floor((vim.o.lines - height) / 2) - 1,
    col = math.floor((vim.o.columns - width) / 2),
    border = "rounded",
    title = " mermaid  q to close · zl/zh to scroll ",
    title_pos = "center",
  })
  vim.wo[win].wrap = false
  vim.wo[win].number = false
  vim.wo[win].relativenumber = false
  vim.wo[win].cursorline = false
  vim.wo[win].sidescrolloff = 0
  vim.wo[win].winhighlight = "NormalFloat:Normal"
  for _, key in ipairs({ "q", "<Esc>" }) do
    vim.keymap.set("n", key, "<cmd>close<cr>", { buffer = buf, nowait = true })
  end
end

return M
