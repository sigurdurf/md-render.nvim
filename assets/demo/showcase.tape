# Static screenshot. Run from the repo root: vhs assets/demo/showcase.tape
Source assets/demo/settings.tape
Output "assets/demo/.out/showcase.gif"
Set Width 1200
Set Height 1050
Hide
Type "clear; nvim -u assets/demo/init.lua -c 'set nocursorline' +2 assets/demo/showcase.md" Enter
Sleep 2s
Show
Sleep 300ms
Screenshot assets/showcase.png
