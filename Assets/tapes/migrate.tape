# Records Assets/migrate.png for the README, at 2x so it stays sharp on Retina screens.
# Before running it:
#   - put depview 1.4.0 or later on your PATH
#   - git clone --depth 1 https://github.com/ProteGO-Safe/ios.git ~/Developer/ProteGO-Safe
# Then, from the depview folder: vhs Assets/tapes/migrate.tape
# The window is wider than the other tapes' so the report's 80 columns fit.

Output .build/vhs/migrate.gif

Set Shell "zsh"
Set FontFamily "Menlo"
Set FontSize 40
Set LineHeight 1.2
Set Width 2200
Set Height 3160
Set Padding 56
Set Theme "Catppuccin Mocha"
Set WindowBar Colorful
Set WindowBarSize 60
Set BorderRadius 24
Set TypingSpeed 40ms
Set WaitPattern /❯\s*$/

# A clean shell with a short prompt, so no user or host name shows up.
# CFFIXED_USER_HOME gives depview an empty cache, so it checks the pods online every time.
Hide
Type `exec env -i HOME="$HOME" PATH="$PATH" TERM="$TERM" LANG=en_US.UTF-8 CFFIXED_USER_HOME="$(mktemp -d)" zsh -f`
Enter
Type `PROMPT='%F{blue}ProteGO-Safe%f %F{magenta}❯%f ' && cd ~/Developer/ProteGO-Safe && clear`
Enter
Show

Type "depview migrate"
Enter
Wait@30s
Sleep 500ms
Screenshot Assets/migrate.png
Sleep 500ms
