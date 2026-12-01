# md-render.nvim

Renders Markdown inside the buffer using treesitter and extmarks. When you enter
insert mode the decorations disappear and you edit the raw source; leaving
insert mode renders it again.

![md-render.nvim rendering headings, lists, callouts, a code block and a table](assets/showcase.png)

**Insert mode shows the source**, leaving it renders again:

![Editing in insert mode shows the raw markdown](assets/insert.gif)

**Tables** are aligned to their visible text; tables wider than the window wrap
their cells, and show their source while the cursor is on them:

![Aligned and wrapped tables](assets/tables.gif)

**Mermaid** diagrams are drawn as text with
[mermaid-ascii](https://github.com/AlexanderGrooff/mermaid-ascii):

![Mermaid flowchart and sequence diagram](assets/mermaid.gif)

Rendered:

- headings (icon + tinted bar, capped at `max_width` so it stays sane on wide screens), setext headings
- bullets (by nesting depth) and task-list checkboxes (checked items dimmed)
- block quotes, horizontal rules
- GitHub-style callouts: `> [!NOTE]`, `[!TIP]`, `[!IMPORTANT]`, `[!WARNING]`, `[!CAUTION]`
- fenced/indented code blocks drawn as a box sized to the code (not the window),
  with padding and a language label + filetype icon at the box's right edge
- inline code, bold/italic/strikethrough delimiters hidden, backslash escapes, HTML entities
- links and images (only the text is shown, with an icon when using a nerd font), autolinks
- pipe tables: columns aligned to the *rendered* width of their contents (after
  `**`, backticks and link URLs are hidden), `:--:` alignment respected, missing
  cells filled in, box-drawing borders all round
- tables too wide for the window (e.g. paragraphs in cells) are redrawn with the
  cell text word-wrapped inside each column, keeping inline highlighting. The
  source rows are hidden; moving the cursor onto them shows the source.
- mermaid diagrams: ```` ```mermaid ```` blocks are drawn as text diagrams by
  [mermaid-ascii](https://github.com/AlexanderGrooff/mermaid-ascii) (flowcharts
  `graph LR/TD`, `sequenceDiagram`, `erDiagram`). The diagram replaces the block
  and the cursor on it shows the source, like wide tables. Rendering is async and
  cached; until it's done, or if it fails or is wider than the window, the block
  shows as code with a note on its label. `:MdRender preview` (cursor in the
  block) opens the diagram in a float without wrapping, so wide diagrams can be
  scrolled sideways (`zl`/`zh`, `zL`/`zH`). Without `mermaid-ascii` on `$PATH`
  mermaid blocks are plain code blocks. Any command that reads the diagram on
  stdin and prints text works (`mermaid.command`).

Known limitation: Neovim wraps lines by their raw (unconcealed) width, so with
`wrap` on, a line that hides a long URL can still wrap even though the rendered
text would fit.


## Requirements

- Neovim 0.11+ with the `markdown` and `markdown_inline` treesitter parsers (bundled with Neovim)
- Optional: a [Nerd Font](https://www.nerdfonts.com/) (set `vim.g.have_nerd_font = true`) for icons
- Optional: [nvim-web-devicons](https://github.com/nvim-tree/nvim-web-devicons) for code block language icons
- Optional: [mermaid-ascii](https://github.com/AlexanderGrooff/mermaid-ascii) for mermaid diagrams
  (`go install github.com/AlexanderGrooff/mermaid-ascii@latest`)

## Install

[lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{
  "sigurdurf/md-render.nvim",
  ft = "markdown",
  opts = {},
}
```

Neovim's built-in package manager (0.12+):

```lua
vim.pack.add({ "https://github.com/sigurdurf/md-render.nvim" })
```

Without calling `setup()` it still works with the defaults.

## Options

```lua
require("md-render").setup({
  filetypes = { "markdown" },
  enabled = true,          -- render on attach
  debounce = 40,           -- ms after a text change
  max_width = 100,         -- cap for heading bars / rules (0 = window width)
  icons = {                -- nerd-font icons are used when vim.g.have_nerd_font is set
    headings = { "◉", "○", "✸", "✿", "◆", "◇" },
    bullets = { "●", "○", "◆", "◇" },
    unchecked = "☐",
    checked = "☑",
    link = "",            -- prefix for links ("󰌹 " with nerd fonts)
    image = "",           -- prefix for images
  },
  headings = { background = true, width = "block" }, -- "full" = whole window line
  code = { background = true, label = true, icon = true, padding = 1, min_width = 30 },
  hr = "─",
  quote = "▎",
  tables = true,
  table_borders = true,    -- top/bottom border lines
  table_wrap = true,       -- wrap cells of tables wider than the window
  table_max_width = 160,   -- max width of a wrapped table (0 = window)
  mermaid = { enabled = true, command = { "mermaid-ascii", "-y", "2" }, timeout = 5000 },
  callouts = {             -- false to disable; add or override kinds by lowercase name
    note = { title = "Note", icon = "ⓘ", hl = "MdRenderNote" },
  },
  links = true,
  dim_checked = true,
})
```

## Commands

`:MdRender [toggle|enable|disable|refresh]` — acts on the current buffer
(default `toggle`). `:MdRender preview` opens the mermaid diagram under the
cursor in a scrollable float (`q` closes it).

## Highlights

All groups are defined with `default = true`, so you can override them:
`MdRenderH1`..`MdRenderH6`, `MdRenderH1Bg`..`MdRenderH6Bg`, `MdRenderCode`,
`MdRenderCodeInline`, `MdRenderCodeLabel`, `MdRenderBullet`,
`MdRenderUnchecked`, `MdRenderChecked`, `MdRenderCheckedText`,
`MdRenderQuote`, `MdRenderHr`, `MdRenderTable`, `MdRenderTableHead`,
`MdRenderLink`, `MdRenderMermaid` (diagram lines), `MdRenderMermaidText`
(diagram labels), and per callout `MdRenderNote`/`MdRenderNoteTitle` (also
`Tip`, `Important`, `Warning`, `Caution`).

## Tests

```bash
nvim --headless -u NONE -l tests/run.lua
```

## Screenshots

The images in `assets/` are recorded with [VHS](https://github.com/charmbracelet/vhs)
from the scripts in `assets/demo/` (needs a Nerd Font, and `mermaid-ascii` for the
mermaid one). From the repo root:

```bash
for t in showcase insert tables mermaid; do vhs assets/demo/$t.tape; done
```

## License

MIT
