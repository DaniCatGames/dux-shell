.pragma library

function parseRequest(line) {
    let request;
    try {
        request = JSON.parse(line);
    } catch (e) {
        return null;
    }
    const types = Array.isArray(request?.types) ? request.types : [];
    const sources = [];
    if (types.includes("monitor")) {
        for (const output of request.outputs ?? [])
            sources.push({
                kind: "monitor",
                key: "monitor:" + output.name,
                output: output.name,
                title: output.title || output.name,
                subtitle: output.description ?? "",
                focused: !!output.focused
            });
    }
    if (types.includes("window")) {
        for (const window of request.windows ?? [])
            sources.push({
                kind: "window",
                key: "window:" + window.identifier,
                identifier: window.identifier,
                appId: window.app_id ?? "",
                title: window.title || window.app_id || "",
                subtitle: "",
                focused: false
            });
    }
    return {
        multiple: !!request.multiple,
        kinds: ["monitor", "window"].filter(kind => types.includes(kind)).concat(request.region && types.includes("monitor") ? ["region"] : []),
        sources: sources
    };
}

function initialSelection(request) {
    if (request.multiple)
        return [];
    const monitors = request.sources.filter(source => source.kind === "monitor");
    const preferred = monitors.find(source => source.focused) ?? (monitors.length === 1 ? monitors[0] : null);
    return preferred ? [preferred.key] : [];
}

function select(selected, key, multiple) {
    if (!multiple)
        return [key];
    return selected.includes(key) ? selected.filter(other => other !== key) : selected.concat([key]);
}

function visibleSources(request, kind, query) {
    const needle = (query ?? "").trim().toLowerCase();
    return (request?.sources ?? []).filter(source => source.kind === kind && (!needle || (source.title + " " + (source.appId ?? "")).toLowerCase().includes(needle)));
}

// A single choice that is filtered out or on another tab must not stay shareable unseen.
function keepVisible(selected, sources, multiple) {
    return multiple ? selected : selected.filter(key => sources.some(source => source.key === key));
}

// The portal takes whole logical pixels, relative to the output.
function regionResponse(output, region) {
    const x = Math.round(region.x);
    const y = Math.round(region.y);
    return {
        selections: [
            {
                kind: "region",
                output: output,
                x: x,
                y: y,
                width: Math.round(region.x + region.width) - x,
                height: Math.round(region.y + region.height) - y
            }
        ]
    };
}

function response(request, selected) {
    const chosen = (request?.sources ?? []).filter(source => selected.includes(source.key));
    return {
        selections: chosen.map(source => source.kind === "monitor" ? {
            kind: "monitor",
            output: source.output
        } : {
            kind: "window",
            identifier: source.identifier
        })
    };
}
