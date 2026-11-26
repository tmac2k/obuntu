# {{ theme_name }}: Obuntu's Starship prompt, written by theme-set. Changes
# here are replaced; your own ~/.config/starship.toml is never used or changed
# while Obuntu's prompt is on (STARSHIP_CONFIG points here).
"$schema" = 'https://starship.rs/config-schema.json'
palette = 'obuntu'
add_newline = false
# Folder, Git, the project's runtime, a slow command's time; then ❯ or ✗.
# User and host show only over SSH (or as root).
format = '$username$hostname$directory$git_branch$git_state$git_status$nodejs$java$python$rust$golang$cmd_duration$line_break$character'

[username]
style_user = 'text'
style_root = 'bold error'
format = '[$user]($style) '

[hostname]
ssh_only = true
style = 'text'
format = '[@$hostname]($style) '

[directory]
style = 'bold directory'
read_only = ' '
read_only_style = 'error'
truncation_length = 3
truncate_to_repo = true
format = '[$path]($style)[$read_only]($read_only_style) '

[git_branch]
symbol = ' '
style = 'branch'
format = '[on](separator) [$symbol$branch]($style) '

[git_state]
style = 'changes'
format = '[\($state( $progress_current/$progress_total)\)]($style) '

[git_status]
style = 'changes'
format = '([\[$all_status$ahead_behind\]]($style) )'

[nodejs]
symbol = ' '
style = 'runtime'
format = '[via](separator) [$symbol($version)]($style) '

[java]
symbol = ' '
style = 'runtime'
format = '[via](separator) [$symbol($version)]($style) '

[python]
symbol = ' '
style = 'runtime'
format = '[via](separator) [$symbol$version( \($virtualenv\))]($style) '

[rust]
symbol = ' '
style = 'runtime'
format = '[via](separator) [$symbol($version)]($style) '

[golang]
symbol = ' '
style = 'runtime'
format = '[via](separator) [$symbol($version)]($style) '

[cmd_duration]
min_time = 2000
style = 'secondary'
format = '[took](separator) [$duration]($style) '

[character]
success_symbol = '[❯](bold success)'
error_symbol = '[✗](bold error)'

# Each color is nudged, if needed, until it reads on the theme's background.
[palettes.obuntu]
text = "{{ readable foreground background 4.5 }}"
secondary = "{{ readable dark_foreground background 3 }}"
directory = "{{ readable accent background 3 }}"
branch = "{{ readable magenta background 3 }}"
success = "{{ readable success background 3 }}"
error = "{{ readable error background 3 }}"
changes = "{{ readable warning background 3 }}"
runtime = "{{ readable cyan background 3 }}"
separator = "{{ readable comment background 2 }}"
