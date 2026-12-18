.pragma library

// xkb matches variants to layouts by position, so the two strings are only
// ever read and written together here.
function parse(layouts, variants) {
    const names = (layouts || "").split(",");
    const vars = (variants || "").split(",");
    const out = [];
    for (let i = 0; i < names.length; i++) {
        const layout = names[i].trim();
        if (!layout)
            continue;
        out.push({
            "layout": layout,
            "variant": (vars[i] || "").trim()
        });
    }
    return out;
}

function serialize(list) {
    const variants = list.map(e => e.variant || "");
    while (variants.length && !variants[variants.length - 1])
        variants.pop();
    return {
        "layouts": list.map(e => e.layout).join(","),
        "variants": variants.join(",")
    };
}

// The tuple handed to localed and the greeter: the raw Advanced rows may hold spaces,
// which localed's keymap check rejects. Null without layouts.
function xkbNames(layouts, variants, model, options) {
    const value = serialize(parse(layouts, variants));
    if (!value.layouts)
        return null;
    return {
        "layout": value.layouts,
        "variant": value.variants,
        "model": (model || "").trim(),
        "options": (options || "").split(",").map(o => o.trim()).filter(o => o).join(",")
    };
}

function remove(list, index) {
    return list.filter((_, i) => i !== index);
}

function describe(registry, entry) {
    const layout = (registry?.layouts || []).find(l => l.name === entry.layout);
    if (!layout)
        return "";
    if (!entry.variant)
        return layout.description;
    return layout.variants.find(v => v.name === entry.variant)?.description ?? "";
}

function code(entry) {
    return entry.variant ? entry.layout + ", " + entry.variant : entry.layout;
}

function key(entry) {
    return entry.layout + "(" + (entry.variant || "") + ")";
}

function pickerEntries(registry, used, systemList, territories) {
    const taken = new Set(used.map(key));
    const system = new Set(systemList.map(key));
    const out = [];
    for (const layout of registry?.layouts || []) {
        const entries = [{
                "layout": layout.name,
                "variant": "",
                "description": layout.description,
                "extra": layout.extra
            }].concat(layout.variants.map(v => ({
                    "layout": layout.name,
                    "variant": v.name,
                    "description": v.description,
                    "extra": v.extra
                })));
        for (const e of entries) {
            if (taken.has(key(e)))
                continue;
            const local = !e.variant && !e.extra && territories.includes(e.layout);
            const rank = system.has(key(e)) ? 0 : local ? 1 : e.extra ? 3 : 2;
            out.push({
                "layout": e.layout,
                "variant": e.variant,
                "description": e.description,
                "suggested": rank < 2,
                "rank": rank
            });
        }
    }
    out.sort((a, b) => a.rank - b.rank || a.description.localeCompare(b.description));
    return out;
}

// Territories of every locale variable, lowercased
function territories(locale) {
    const out = [];
    for (const value of Object.values(locale || {})) {
        const match = /^[a-z]+_([A-Za-z]+)/.exec(value || "");
        const territory = match ? match[1].toLowerCase() : "";
        if (territory && !out.includes(territory))
            out.push(territory);
    }
    return out;
}
