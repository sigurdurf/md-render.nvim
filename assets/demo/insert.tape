# Insert mode shows the source. Run from the repo root: vhs assets/demo/insert.tape
Source assets/demo/settings.tape
Output assets/insert.gif
Set Width 1100
Set Height 620
Set Framerate 20
Hide
Type "clear; nvim -u assets/demo/init.lua assets/demo/insert.md" Enter
Sleep 2s
Show
Sleep 1.5s
Type "jj"
Sleep 400ms
Type "A"
Sleep 1.2s
Type " Also *faster*."
Sleep 800ms
Escape
Sleep 1.5s
Type "5j"
Sleep 400ms
Type "o"
Sleep 300ms
Type "- [ ] Write the blog post"
Sleep 800ms
Escape
Sleep 2.5s
