local M = {}

local function nerd()
  return vim.g.have_nerd_font and true or false
end

local function default_icons()
  if nerd() then
    return {
      headings = { "\u{F0CA1}", "\u{F0CA3}", "\u{F0CA5}", "\u{F0CA7}", "\u{F0CA9}", "\u{F0CAB}" },
      bullets = { "●", "○", "◆", "◇" },
      unchecked = "\u{F0131}",
      checked = "\u{F0C52}",
      link = "\u{F0339} ",
      image = "\u{F0976} ",
    }
  end
  return {
    headings = { "◉", "○", "✸", "✿", "◆", "◇" },
    bullets = { "●", "○", "◆", "◇" },
    unchecked = "☐",
    checked = "☑",
    link = "",
    image = "",
  }
end

local function default_callouts()
  local n = nerd()
  local function c(title, nerd_icon, plain_icon, hl)
    return { title = title, icon = n and nerd_icon or plain_icon, hl = hl }
  end
  local note = c("Note", "\u{F02FD}", "ⓘ", "MdRenderNote")
  local tip = c("Tip", "\u{F0336}", "✦", "MdRenderTip")
  local important = c("Important", "\u{F017E}", "❢", "MdRenderImportant")
  local warning = c("Warning", "\u{F002A}", "△", "MdRenderWarning")
  local caution = c("Caution", "\u{F0CE6}", "⊘", "MdRenderCaution")
  return {
    note = note,
    info = vim.tbl_extend("force", note, { title = "Info" }),
    tip = tip,
    hint = vim.tbl_extend("force", tip, { title = "Hint" }),
    important = important,
    warning = warning,
    caution = caution,
    danger = vim.tbl_extend("force", caution, { title = "Danger" }),
  }
end

---@class MdRenderConfig
M.defaults = {
  --- Filetypes to attach to automatically.
  filetypes = { "markdown" },
  --- Render buffers as soon as they are attached.
  enabled = true,
  --- Milliseconds to wait after a text change before re-rendering.
  debounce = 40,
  --- Icons. Unset fields fall back to defaults (nerd-font icons when vim.g.have_nerd_font is set).
  icons = {},
  --- Max width (columns) of full-width decorations: heading bars, horizontal rules,
  --- setext underlines. They never exceed the window either. 0 = use the window width.
  max_width = 100,
  headings = {
    --- Tint the heading with a background bar derived from the heading colour.
    background = true,
    --- "block": the bar spans `max_width` (or the window if narrower). "full": the whole window line.
    width = "block",
  },
  code = {
    --- Background on fenced/indented code blocks.
    background = true,
    --- Show the language name (right-aligned on the first line of code).
    label = true,
    --- Show a filetype icon next to the label (needs nvim-web-devicons).
    icon = true,
    --- Spaces of padding on each side of the code.
    padding = 1,
    --- The block's background is as wide as its longest line (+ padding), but at least this.
    min_width = 30,
  },
  --- Character used to draw horizontal rules.
  hr = "─",
  --- Character replacing `>` in block quotes.
  quote = "▎",
  --- Render pipe tables with aligned columns and box-drawing separators.
  tables = true,
  --- Draw a top and bottom border around tables.
  table_borders = true,
  --- Tables too wide for the window are redrawn with their cell text wrapped inside
  --- the columns (the source shows while the cursor is on it). false = always align in place.
  table_wrap = true,
  --- Max total width of a wrapped table, so prose cells stay readable on wide screens (0 = window).
  table_max_width = 160,
  mermaid = {
    --- Replace ```mermaid blocks with a text diagram (the source shows while the cursor is on it).
    --- Does nothing unless `command` is installed.
    enabled = true,
    --- Renderer: reads the diagram on stdin, prints the drawing on stdout.
    command = { "mermaid-ascii", "-y", "2" },
    --- Milliseconds before a render is abandoned.
    timeout = 5000,
  },
  --- GitHub-style callouts (`> [!NOTE]`). Keys are lowercase kinds; set to false to disable.
  callouts = {},
  --- Hide link URLs / brackets, showing only the link text.
  links = true,
  --- Dim the text of checked task-list items.
  dim_checked = true,
}

---@type MdRenderConfig
M.options = vim.deepcopy(M.defaults)

function M.set(opts)
  M.options = vim.tbl_deep_extend("force", vim.deepcopy(M.defaults), opts or {})
  M.options.icons = vim.tbl_deep_extend("force", default_icons(), M.options.icons or {})
  if M.options.callouts ~= false then
    M.options.callouts = vim.tbl_deep_extend("force", default_callouts(), M.options.callouts or {})
  end
end

M.set()

return M
