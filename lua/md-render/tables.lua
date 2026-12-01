--- Pipe tables.
---
--- Two layouts:
---  * aligned: the table fits the window. Cells are padded in place with inline
---    virtual text, so the source rows stay on screen and the cursor can move
---    through them normally.
---  * wrapped: the table is wider than the window (e.g. cells holding whole
---    paragraphs). The source rows are hidden (`conceal_lines`) and the table is
---    drawn as virtual lines with the cell text word-wrapped inside each column.
---    When the cursor moves onto the hidden rows the table shows its source instead.
local D = require("md-render.draw")

local T = {}

local HL = "MdRenderTable"
local MIN_COL = 6

--- Split a table row into cells using the parser's `|` tokens.
local function parse_row(ctx, node)
  local row, sc = node:range()
  local line = ctx.lines[row + 1]
  local pipes = {}
  for c in node:iter_children() do
    if c:type() == "|" then
      local _, col = c:range()
      pipes[#pipes + 1] = col
    end
  end

  local start = sc
  while line:sub(start + 1, start + 1):match("%s") do
    start = start + 1
  end
  local leading = pipes[1] == start
  local bounds = {}
  if not leading then
    bounds[#bounds + 1] = start - 1 -- virtual pipe just before the first cell
  end
  vim.list_extend(bounds, pipes)
  local trailing = #pipes > 0 and line:sub(pipes[#pipes] + 2):match("^%s*$") ~= nil
  if not trailing then
    bounds[#bounds + 1] = #line
  end

  local cells = {}
  for i = 1, #bounds - 1 do
    local s, e = bounds[i] + 1, bounds[i + 1]
    local text = line:sub(s + 1, e)
    local ls = text:match("^%s*()") - 1
    local te = text:match("()%s*$") - 1
    cells[#cells + 1] = { s = s, e = e, cs = s + ls, ce = s + math.max(te, ls) }
  end
  return { row = row, sc = sc, line = line, pipes = pipes, leading = leading, trailing = trailing, cells = cells }
end

local function alignment(cell_node)
  local left = D.child_of_type(cell_node, "^pipe_table_align_left$")
  local right = D.child_of_type(cell_node, "^pipe_table_align_right$")
  if left and right then
    return "center"
  elseif right then
    return "right"
  end
  return "left"
end

local function border(widths, l, m, r)
  local parts = {}
  for i, w in ipairs(widths) do
    parts[i] = string.rep("─", w + 2)
  end
  return l .. table.concat(parts, m) .. r
end

local function split_pad(pad, align)
  local lp = align == "right" and pad or align == "center" and math.floor(pad / 2) or 0
  return lp, pad - lp
end

---------------------------------------------------------------------------
-- Aligned layout
---------------------------------------------------------------------------

--- Width Neovim will use to wrap `r` once the aligned layout is applied.
local function aligned_wrap_width(ctx, r, widths)
  local w = D.wrap_width(ctx, r.row) + #r.pipes
  for i, c in ipairs(r.cells) do
    w = w + (widths[i] - c.width) + 2
  end
  if not r.leading then
    w = w + 1
  end
  if not r.trailing then
    w = w + 1
  end
  for i = #r.cells + 1, #widths do
    w = w + widths[i] + 3
  end
  return w
end

local function render_aligned(ctx, t)
  local widths, aligns = t.widths, t.aligns
  for _, r in ipairs(t.rows) do
    -- replace pipes with inline text (not overlays): overlays would land on padding
    -- inserted at the same column. Priority 205 puts them after a cell's right padding.
    for _, col in ipairs(r.pipes) do
      D.conceal(ctx, r.row, col, r.row, col + 1)
      D.inline(ctx, r.row, col, "│", HL, 205)
    end
    for i, c in ipairs(r.cells) do
      local lp, rp = split_pad(widths[i] - c.width, aligns[i])
      local left = { { " " .. string.rep(" ", lp) } }
      if i == 1 and not r.leading then
        table.insert(left, 1, { "│", HL })
      end
      D.conceal(ctx, r.row, c.s, r.row, c.cs)
      D.conceal(ctx, r.row, c.ce, r.row, c.e)
      -- low priority: padding goes before anything else inserted at the cell start (e.g. link icons)
      D.inline(ctx, r.row, c.s, left, nil, 50)
      D.inline(ctx, r.row, c.ce, string.rep(" ", rp) .. " ", nil, 200)
      if r.header and c.ce > c.cs then
        D.highlight(ctx, r.row, c.cs, r.row, c.ce, "MdRenderTableHead", { priority = 110 })
      end
    end
    -- close the row and fill in missing cells
    local tail = {}
    if not r.trailing then
      tail[#tail + 1] = { "│", HL }
    end
    for i = #r.cells + 1, #widths do
      tail[#tail + 1] = { string.rep(" ", widths[i] + 2) }
      tail[#tail + 1] = { "│", HL }
    end
    if #tail > 0 then
      D.inline(ctx, r.row, #r.line, tail, nil, 210)
    end
  end

  -- delimiter row: draw over it (an overlay, unlike inline text, doesn't add to the
  -- width Neovim wraps the row at) and hide whatever raw text sticks out past it
  local d = t.delim
  local line = border(widths, "├", "┼", "┤")
  D.overlay(ctx, d.row, d.sc, line, HL)
  D.conceal(ctx, d.row, math.min(d.sc + vim.fn.strdisplaywidth(line), #d.line), d.row, #d.line)

  if ctx.opts.table_borders then
    D.mark(ctx, t.rows[1].row, 0, {
      virt_lines = { { { t.indent .. border(widths, "┌", "┬", "┐"), HL } } },
      virt_lines_above = true,
    })
    D.mark(ctx, t.rows[#t.rows].row, 0, {
      virt_lines = { { { t.indent .. border(widths, "└", "┴", "┘"), HL } } },
    })
  end
end

---------------------------------------------------------------------------
-- Wrapped layout
---------------------------------------------------------------------------

--- Share `target` columns between columns: narrow columns keep their natural
--- width, the rest split what is left evenly.
local function fit_widths(natural, target)
  local n = #natural
  local widths, open, count, remaining = {}, {}, n, target
  for i = 1, n do
    open[i] = true
  end
  while count > 0 do
    local cap = math.floor(remaining / count)
    local settled = false
    for i = 1, n do
      if open[i] and natural[i] <= cap then
        widths[i], open[i] = natural[i], nil
        remaining, count = remaining - natural[i], count - 1
        settled = true
      end
    end
    if not settled then
      local extra = remaining - cap * count
      for i = 1, n do
        if open[i] then
          widths[i] = cap + (extra > 0 and 1 or 0)
          extra = extra - 1
        end
      end
      break
    end
  end
  for i = 1, n do
    widths[i] = math.max(widths[i], math.min(natural[i], MIN_COL))
  end
  return widths
end

local hl_query
local function highlights_query()
  if hl_query == nil then
    local ok, q = pcall(vim.treesitter.query.get, "markdown_inline", "highlights")
    hl_query = ok and q or false
  end
  return hl_query
end

--- Highlight spans on `row`: treesitter captures plus our own single-row highlights.
local function row_spans(ctx, row)
  ctx.span_cache = ctx.span_cache or {}
  if ctx.span_cache[row] then
    return ctx.span_cache[row]
  end
  local spans = {}
  ctx.span_cache[row] = spans
  local q = highlights_query()
  if q then
    for _, root in ipairs(ctx.inline_roots) do
      local rs, _, re = root:range()
      if row >= rs and row <= re then
        for id, node in q:iter_captures(root, ctx.buf, row, row + 1) do
          local name = q.captures[id]
          if not name:match("^_") and name ~= "conceal" and name ~= "spell" and name ~= "nospell" then
            local sr, sc, er, ec = node:range()
            if sr <= row and er >= row then
              spans[#spans + 1] = { sr < row and 0 or sc, er > row and math.huge or ec, "@" .. name .. ".markdown_inline" }
            end
          end
        end
      end
    end
  end
  vim.list_extend(spans, ctx.hls[row] or {})
  return spans
end

--- What [a, b) on `row` looks like once rendered, as a list of {char, hl, width} items.
local function visible_items(ctx, row, a, b, base_hl)
  local line = ctx.lines[row + 1]
  local hidden, inserts, replacements = {}, {}, {}
  for _, adj in ipairs(ctx.adjust[row] or {}) do
    local s, e, _, chunks = adj[1], adj[2], adj[3], adj[4]
    if s == e then
      if s >= a and s < b and chunks then
        inserts[s] = inserts[s] or {}
        vim.list_extend(inserts[s], chunks)
      end
    else
      for i = math.max(s, a), math.min(e, b) - 1 do
        hidden[i] = true
      end
      if chunks and s >= a and s < b then
        replacements[s] = chunks
      end
    end
  end
  local spans = row_spans(ctx, row)

  local items = {}
  local function push_chunks(chunks)
    for _, c in ipairs(chunks) do
      for ch in c[1]:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        items[#items + 1] = { ch, c[2] and { base_hl, c[2] } or { base_hl }, vim.fn.strdisplaywidth(ch) }
      end
    end
  end

  local i = a
  while i < b do
    if inserts[i] then
      push_chunks(inserts[i])
    end
    local ch = line:match("^[%z\1-\127\194-\244][\128-\191]*", i + 1) or line:sub(i + 1, i + 1)
    if hidden[i] then
      if replacements[i] then
        push_chunks(replacements[i])
      end
    else
      local groups = { base_hl }
      for _, s in ipairs(spans) do
        if i >= s[1] and i < s[2] then
          groups[#groups + 1] = s[3]
        end
      end
      items[#items + 1] = { ch, groups, vim.fn.strdisplaywidth(ch) }
    end
    i = i + #ch
  end
  return items
end

--- Word-wrap items into lines of at most `width` cells. Returns a list of {items, width}.
local function wrap(items, width)
  local words, cur = {}, nil
  for _, it in ipairs(items) do
    local space = it[1]:match("^%s$") ~= nil
    if not cur or cur.space ~= space then
      cur = { space = space, items = {}, width = 0 }
      words[#words + 1] = cur
    end
    cur.items[#cur.items + 1] = it
    cur.width = cur.width + it[3]
  end

  local lines, line = {}, { items = {}, width = 0 }
  local pending -- a space run waiting to see if the next word fits on the line
  local function flush()
    lines[#lines + 1] = line
    line, pending = { items = {}, width = 0 }, nil
  end
  local function add(list, w)
    vim.list_extend(line.items, list)
    line.width = line.width + w
  end

  for _, word in ipairs(words) do
    if word.space then
      pending = line.width > 0 and word or nil
    else
      local sw = pending and pending.width or 0
      if line.width > 0 and line.width + sw + word.width > width then
        flush()
        sw = 0
      end
      if pending and sw > 0 then
        add(pending.items, pending.width)
      end
      pending = nil
      if word.width <= width - line.width then
        add(word.items, word.width)
      else
        -- longer than a whole line: break it anywhere
        for _, it in ipairs(word.items) do
          if line.width + it[3] > width and line.width > 0 then
            flush()
          end
          add({ it }, it[3])
        end
      end
    end
  end
  if line.width > 0 or #lines == 0 then
    flush()
  end
  return lines
end

--- Turn a wrapped line's items into virt_text chunks, merging runs with the same highlight.
local function to_chunks(items)
  local chunks, key = {}, nil
  for _, it in ipairs(items) do
    local k = table.concat(it[2], ",")
    if k == key then
      chunks[#chunks][1] = chunks[#chunks][1] .. it[1]
    else
      chunks[#chunks + 1] = { it[1], it[2] }
      key = k
    end
  end
  return chunks
end

local function render_wrapped(ctx, t, anchor_row, above)
  local n = #t.widths
  local overhead = 3 * n + 1
  local avail = ctx.win_width
  local cap = ctx.opts.table_max_width
  if cap and cap > 0 then
    avail = math.min(avail, cap)
  end
  local widths = fit_widths(t.widths, math.max(avail - #t.indent - overhead, n * MIN_COL))

  local lines = {}
  local function add(chunks)
    if t.indent ~= "" then
      table.insert(chunks, 1, { t.indent })
    end
    lines[#lines + 1] = chunks
  end

  if ctx.opts.table_borders then
    add({ { border(widths, "┌", "┬", "┐"), HL } })
  end
  for ri, r in ipairs(t.rows) do
    local base = r.header and "MdRenderTableHead" or "Normal"
    local cell_lines, height = {}, 1
    for i = 1, n do
      local c = r.cells[i]
      local items = c and visible_items(ctx, r.row, c.cs, c.ce, base) or {}
      cell_lines[i] = wrap(items, widths[i])
      height = math.max(height, #cell_lines[i])
    end
    for k = 1, height do
      local chunks = { { "│", HL } }
      for i = 1, n do
        local l = cell_lines[i][k]
        local lp, rp = split_pad(widths[i] - (l and l.width or 0), t.aligns[i])
        chunks[#chunks + 1] = { " " .. string.rep(" ", lp) }
        if l then
          vim.list_extend(chunks, to_chunks(l.items))
        end
        chunks[#chunks + 1] = { string.rep(" ", rp) .. " " }
        chunks[#chunks + 1] = { "│", HL }
      end
      add(chunks)
    end
    if ri < #t.rows then
      add({ { border(widths, "├", "┼", "┤"), HL } })
    end
  end
  if ctx.opts.table_borders then
    add({ { border(widths, "└", "┴", "┘"), HL } })
  end

  for row = t.sr, t.er do
    D.mark(ctx, row, 0, { conceal_lines = "" })
  end
  D.mark(ctx, anchor_row, 0, { virt_lines = lines, virt_lines_above = above })
  ctx.hidden_ranges[#ctx.hidden_ranges + 1] = { t.sr, t.er }
end

---------------------------------------------------------------------------

function T.render(ctx, node)
  if not ctx.opts.tables then
    return
  end

  local t = { rows = {}, aligns = {} }
  for child in node:iter_children() do
    local type = child:type()
    if type == "pipe_table_header" or type == "pipe_table_row" then
      local r = parse_row(ctx, child)
      r.header = type == "pipe_table_header"
      t.rows[#t.rows + 1] = r
    elseif type == "pipe_table_delimiter_row" then
      t.delim = parse_row(ctx, child)
      for c in child:iter_children() do
        if c:type() == "pipe_table_delimiter_cell" then
          t.aligns[#t.aligns + 1] = alignment(c)
        end
      end
    end
  end
  if #t.rows == 0 or not t.delim then
    return
  end
  t.sr = node:range()
  t.er = D.last_row(node)
  t.indent = string.rep(" ", vim.fn.strdisplaywidth(t.rows[1].line:sub(1, t.rows[1].sc)))

  -- natural column widths from the visible (post-conceal) cell contents
  t.widths = {}
  for i = 1, #t.aligns do
    t.widths[i] = 1
  end
  for _, r in ipairs(t.rows) do
    for i, c in ipairs(r.cells) do
      c.width = D.visible_width(ctx, r.row, c.cs, c.ce)
      t.widths[i] = math.max(t.widths[i] or 1, c.width)
    end
  end
  for i = 1, #t.widths do
    t.aligns[i] = t.aligns[i] or "left"
  end

  -- Does the aligned layout fit without Neovim wrapping any row? (Neovim wraps on the
  -- raw width, so concealed text counts too.)
  local rendered = vim.fn.strdisplaywidth(border(t.widths, "│", "│", "│"))
  local fits = #t.indent + rendered <= ctx.win_width and D.wrap_width(ctx, t.delim.row) <= ctx.win_width
  for _, r in ipairs(t.rows) do
    fits = fits and aligned_wrap_width(ctx, r, t.widths) <= ctx.win_width
  end
  if ctx.opts.table_wrap == false then
    fits = true
  end

  -- the wrapped layout hangs its virtual lines off a visible neighbouring row
  local below = t.er + 1 < #ctx.lines and t.er + 1 or nil
  local above = t.sr > 0 and t.sr - 1 or nil
  local cursor_inside = ctx.cursor_row and ctx.cursor_row >= t.sr and ctx.cursor_row <= t.er

  if fits or not (below or above) then
    render_aligned(ctx, t)
  elseif cursor_inside then
    -- cursor is on the (otherwise hidden) source: show it, like insert mode
    ctx.hidden_ranges[#ctx.hidden_ranges + 1] = { t.sr, t.er, revealed = true }
  elseif below then
    render_wrapped(ctx, t, below, true)
  else
    render_wrapped(ctx, t, above, false)
  end
end

return T
