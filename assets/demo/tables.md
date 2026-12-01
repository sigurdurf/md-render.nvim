## Tables

| Name  | Lang |  Stars |
|:------|:----:|-------:|
| alpha | Lua  |  1,204 |
| beta  | Go   |     87 |
| gamma | Rust | 12,000 |

Tables wider than the window wrap their cells:

| Component | Role |
|---|---|
| Collector | Pulls inventory from every upstream source on a schedule, validates each snapshot against the schema and keeps a private archive of every run for auditing. |
| Hub | Serves inventory and topology from the published snapshots behind an authenticated HTTPS gateway, and exposes a small JSON API for other tools. |
| Checker | Distributed agents that pick up assignments from the registry, probe each asset and report results back over the API. |

The end.
