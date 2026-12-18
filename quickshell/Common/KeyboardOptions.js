.pragma library

// "" writes no option, which is xkb's own behavior for that group.
const groups = {
    "switchShortcut": {
        "values": ["grp:alt_shift_toggle", "grp:shifts_toggle", "grp:caps_toggle", "grp:ctrl_shift_toggle", ""],
        "match": o => o.startsWith("grp:")
    },
    "capsLock": {
        "values": ["", "ctrl:nocaps", "ctrl:swapcaps", "caps:escape", "caps:swapescape", "caps:backspace"],
        "match": o => o.startsWith("caps:") || o === "ctrl:nocaps" || o === "ctrl:swapcaps"
    },
    "compose": {
        "values": ["", "compose:ralt", "compose:rctrl", "compose:menu", "compose:caps"],
        "match": o => o.startsWith("compose:")
    },
    "altSuper": {
        "values": ["", "altwin:swap_alt_win"],
        "match": o => o === "altwin:swap_alt_win"
    }
};

// One key can do one job: giving Caps Lock a new one drops its old one.
function usesCaps(option) {
    return option === "grp:caps_toggle" || option === "compose:caps" || groups.capsLock.match(option);
}

function split(options) {
    return (options || "").split(",").map(o => o.trim()).filter(o => o);
}

function values(group) {
    return groups[group].values;
}

// May return an option outside values(group) when it was written by hand.
function valueFor(group, options) {
    return split(options).find(groups[group].match) || "";
}

function withValue(group, options, value) {
    const match = groups[group].match;
    const list = split(options);
    const at = list.findIndex(match);
    const caps = usesCaps(value);
    const kept = [];
    for (let i = 0; i < list.length; i++) {
        if (i === at && value)
            kept.push(value);
        else if (!match(list[i]) && !(caps && usesCaps(list[i])))
            kept.push(list[i]);
    }
    if (at < 0 && value)
        kept.push(value);
    return kept.join(",");
}

// A model missing from the registry is kept so the dropdown still shows it.
function models(registry, current) {
    const list = ((registry && registry.models) || []).slice().sort((a, b) => a.description.localeCompare(b.description));
    if (current && !list.some(m => m.name === current))
        list.push({
            "name": current,
            "description": current
        });
    return list;
}
