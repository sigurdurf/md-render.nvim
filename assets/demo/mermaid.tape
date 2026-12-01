# Mermaid diagrams (needs mermaid-ascii on PATH). Run from the repo root: vhs assets/demo/mermaid.tape
Source assets/demo/settings.tape
Output assets/mermaid.gif
Set Width 1000
Set Height 760
Set Framerate 20
Hide
Type "clear; nvim -u assets/demo/init.lua assets/demo/mermaid.md" Enter
Sleep 2.5s
Show
Sleep 2.5s
Type "3j"
Sleep 2.5s
Type "G"
Sleep 2.5s
