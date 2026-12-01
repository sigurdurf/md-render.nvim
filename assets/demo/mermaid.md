## Mermaid

```mermaid
graph LR
  Source --> Parser
  Parser --> Renderer
  Renderer --> Buffer
```

```mermaid
sequenceDiagram
  Editor->>Plugin: InsertLeave
  Plugin->>Renderer: diagram text
  Renderer-->>Plugin: drawing
```

Rendered with `mermaid-ascii`.
