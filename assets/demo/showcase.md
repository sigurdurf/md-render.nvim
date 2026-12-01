# md-render.nvim

Markdown rendered **in the buffer**, with *emphasis*, `inline code`,
~~strikethrough~~ and [links](https://github.com/sigurdurf/md-render.nvim).

## Lists and tasks

- Treesitter and extmarks, no external tools
  - Nested bullets get their own icon
- [x] Render headings, lists and quotes
- [ ] Ship it

> [!TIP]
> Enter insert mode to edit the raw source.

> [!WARNING]
> Long URLs can still make Neovim wrap lines early.

### Code

```lua
require("md-render").setup({
  max_width = 100,
  code = { min_width = 40 },
})
```

| Feature    | Status  | Notes                       |
|------------|:-------:|-----------------------------|
| Headings   | **yes** | icon and tinted bar         |
| Tables     | **yes** | aligned to the visible text |
| Mermaid    | **yes** | via `mermaid-ascii`         |

