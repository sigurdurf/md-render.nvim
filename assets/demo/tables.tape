# Aligned and wrapped tables. Run from the repo root: vhs assets/demo/tables.tape
Source assets/demo/settings.tape
Output assets/tables.gif
Set Width 1100
Set Height 900
Set Framerate 20
Hide
Type "clear; nvim -u assets/demo/init.lua assets/demo/tables.md" Enter
Sleep 2s
Show
Sleep 2.5s
Type "10j"
Sleep 2.5s
Type "j"
Sleep 600ms
Type "j"
Sleep 600ms
Type "j"
Sleep 600ms
Type "j"
Sleep 1s
Type "G"
Sleep 2.5s
