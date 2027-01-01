const assert = require("node:assert/strict");
const vm = require("node:vm");
const source = require("node:fs").readFileSync(__dirname + "/CompanionUI/Native.js", "utf8");
const {snapshot, rulesChanged} = vm.runInNewContext(source + "\n({snapshot, rulesChanged})");
const state = {backend: "firewalld", active: true, defaultZone: "home",
    zones: [{name: "home"}, {name: "public", active: true, interfaces: ["wifi"],
        rules: [{kind:"port", target:"53317", proto:"tcp"}, {kind:"service", target:"ssh"}]}]};
const running = snapshot(state, "enabled");
assert.equal(running.default, "home");
assert.deepEqual(Object.keys(running.active), ["public"]);
assert.equal(running.serviceAction, "stop");
assert.equal(snapshot({...state, active:false}).serviceAction, "start");
assert.equal(snapshot({...state, conflict:true}).serviceAction, undefined);
assert.equal(snapshot({...state, backend:"ufw"}).state, "unavailable");
assert.equal(snapshot({...state, error:"read failed"}).serviceAction, undefined);
const locked = snapshot({...state, locked:true});
assert(!rulesChanged(locked, running));
assert(!rulesChanged(running, locked));
state.zones.reverse();
state.zones[0].rules.reverse();
assert(!rulesChanged(running, snapshot(state)));
state.zones[0].rules.push({kind:"port", target:"53317", proto:"udp"});
assert(rulesChanged(running, snapshot(state)));
console.log("Native state and alert checks passed");
