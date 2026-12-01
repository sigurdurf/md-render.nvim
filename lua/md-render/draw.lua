--- Extmark primitives shared by the renderers.
---
--- Every conceal / inline insertion / highlight on a single row is also recorded
--- in the render context, so later passes (tables) can work out what a range of
--- text looks like once rendered.
local api = vim.api

local D = {}

D.ns = api.nvim_create_namespace("md-render")

local PRIORITY = 120

---@class MdRenderAdjust
---@field [1] integer start col
---@field [2] integer end col (== start col for an inline insertion)
---@field [3] integer display width of the replacement / insertion
---@field [4]? table virt_text chunks of the replacement / insertion

---@class MdRenderCtx
---@field buf integer
---@field lines string[]
---@field opts MdRenderConfig
---@field width integer render width for full-width decorations (capped by max_width)
---@field win_width integer usable text width of the narrowest window showing the buffer
---@field cursor_row? integer cursor row (0-based) when the buffer is in the current window
---@field adjust table<integer, MdRenderAdjust[]>
---@field hls table<integer, {[1]: integer, [2]: integer, [3]: string}[]> single-row highlights we added
---@field inline_roots TSNode[]
---@field hidden_ranges {[1]: integer, [2]: integer}[] row ranges replaced by virtual lines

function D.mark(ctx, row, col, opts)
  opts.strict = false
  opts.priority = opts.priority or PRIORITY
  pcall(api.nvim_buf_set_extmark, ctx.buf, D.ns, row, col, opts)
end

local function record(ctx, row, sc, ec, width, chunks)
  local list = ctx.adjust[row]
  if not list then
    list = {}
    ctx.adjust[row] = list
  end
  list[#list + 1] = { sc, ec, width, chunks }
end

function D.chunks_width(chunks)
  local w = 0
  for _, c in ipairs(chunks) do
    w = w + vim.fn.strdisplaywidth(c[1])
  end
  return w
end

--- Conceal a range, optionally replacing it with a single character.
function D.conceal(ctx, sr, sc, er, ec, char)
  if sr == er and sc >= ec then
    return
  end
  D.mark(ctx, sr, sc, { end_row = er, end_col = ec, conceal = char or "" })
  if sr == er then
    record(ctx, sr, sc, ec, char and vim.fn.strdisplaywidth(char) or 0, char and { { char } } or nil)
  end
end

--- Insert virtual text before `col`. `chunks` is a string or a list of {text, hl} chunks.
function D.inline(ctx, row, col, chunks, hl, priority)
  if type(chunks) == "string" then
    chunks = { { chunks, hl } }
  end
  local width = D.chunks_width(chunks)
  if width == 0 then
    return
  end
  D.mark(ctx, row, col, { virt_text = chunks, virt_text_pos = "inline", priority = priority })
  record(ctx, row, col, col, width, chunks)
end

--- Hide [sc, ec) on `row` and show `text` in its place.
function D.replace(ctx, row, sc, ec, text, hl)
  D.conceal(ctx, row, sc, row, ec)
  D.inline(ctx, row, sc, text, hl)
end

function D.overlay(ctx, row, col, text, hl)
  D.mark(ctx, row, col, { virt_text = { { text, hl } }, virt_text_pos = "overlay" })
end

function D.highlight(ctx, sr, sc, er, ec, hl, extra)
  local opts = { end_row = er, end_col = ec, hl_group = hl }
  for k, v in pairs(extra or {}) do
    opts[k] = v
  end
  D.mark(ctx, sr, sc, opts)
  if sr == er then
    local list = ctx.hls[sr] or {}
    ctx.hls[sr] = list
    list[#list + 1] = { sc, ec, hl }
  end
end

--- Display width of [a, b) on `row` once conceals and inline insertions are applied.
function D.visible_width(ctx, row, a, b)
  local line = ctx.lines[row + 1]
  local hidden = {}
  local extra = 0
  for _, adj in ipairs(ctx.adjust[row] or {}) do
    local s, e, w = adj[1], adj[2], adj[3]
    if s ~= e then
      for i = math.max(s, a), math.min(e, b) - 1 do
        hidden[i] = true
      end
    end
    if s >= a and s < b then
      extra = extra + w
    end
  end
  local parts = {}
  for i = a, b - 1 do
    if not hidden[i] then
      parts[#parts + 1] = line:sub(i + 1, i + 1)
    end
  end
  return vim.fn.strdisplaywidth(table.concat(parts)) + extra
end

--- Width Neovim uses when wrapping `row`: concealed text still counts, inline text is added.
function D.wrap_width(ctx, row)
  local w = vim.fn.strdisplaywidth(ctx.lines[row + 1])
  for _, adj in ipairs(ctx.adjust[row] or {}) do
    if adj[1] == adj[2] then
      w = w + adj[3]
    end
  end
  return w
end

--- Last row actually covered by a node (nodes often end at col 0 of the next line).
function D.last_row(node)
  local _, _, er, ec = node:range()
  if ec == 0 then
    er = er - 1
  end
  return er
end

function D.child_of_type(node, pattern)
  for child in node:iter_children() do
    if child:type():match(pattern) then
      return child
    end
  end
end

function D.has_ancestor(node, type)
  local p = node:parent()
  while p do
    if p:type() == type then
      return true
    end
    p = p:parent()
  end
  return false
end

return D
