# {{ theme_name }}: mako's notification colors, written by theme-set.
# mako runs only in the niri session (started with -c pointing here).
font=JetBrainsMono Nerd Font 11
background-color={{ background }}
text-color={{ foreground }}
border-color={{ accent }}
progress-color=over {{ selection }}
border-size=2
border-radius=8
padding=12
margin=12
width=380
default-timeout=6000
max-visible=5

[urgency=low]
border-color={{ muted }}

[urgency=critical]
border-color={{ red }}
default-timeout=0
