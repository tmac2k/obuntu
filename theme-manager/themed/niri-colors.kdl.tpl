// {{ theme_name }}: niri's colors, written by theme-set. niri includes this
// file from ~/.config/niri/config.kdl and reloads it when it changes.
layout {
    background-color "{{ background }}"
    focus-ring {
        active-color "{{ accent }}"
        inactive-color "{{ inactive_border }}"
        urgent-color "{{ red }}"
    }
    border {
        active-color "{{ accent }}"
        inactive-color "{{ inactive_border }}"
        urgent-color "{{ red }}"
    }
    insert-hint {
        color "{{ accent }}80"
    }
    tab-indicator {
        active-color "{{ accent }}"
        inactive-color "{{ muted }}"
    }
}

overview {
    backdrop-color "{{ darker_background }}"
}
