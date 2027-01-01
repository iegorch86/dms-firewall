function snapshot(data, boot) {
    if (data.conflict || (data.backend !== "firewalld" && !data.installed?.includes("firewalld")))
        return {state: "unavailable", boot: boot};
    if (data.backend !== "firewalld" && data.active)
        return {state: "unavailable", boot: boot};
    if (data.error)
        return {state: "unknown", error: data.error, boot: boot};
    if (!data.active)
        return {state: "stopped", boot: boot, serviceAction: "start"};

    const active = {};
    const rules = {};
    for (const zone of (data.zones || []).slice().sort((a, b) => a.name.localeCompare(b.name))) {
        if (zone.active)
            active[zone.name] = {interfaces: (zone.interfaces || []).slice().sort()};
        if (!data.locked)
            rules[zone.name] = (zone.rules || []).map(r => JSON.stringify([r.kind, r.action, r.target, r.proto, r.source, r.raw])).sort();
    }
    return {state: "running", serviceAction: "stop", boot: boot, active: active,
            default: data.defaultZone, locked: !!data.locked, runtime: data.locked ? null : rules};
}

function rulesChanged(before, after) {
    if (before.locked || after.locked || before.native !== after.native)
        return false;
    return JSON.stringify(before.runtime) !== JSON.stringify(after.runtime) ||
        !!(before.permanent && after.permanent && JSON.stringify(before.permanent) !== JSON.stringify(after.permanent));
}
