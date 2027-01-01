"""Unprivileged firewalld reader and narrowly scoped command builder for DMS."""
import json
import re
import subprocess
import sys

NAME = "org.fedoraproject.FirewallD1"
PATH = "/org/fedoraproject/FirewallD1"
UNIT = "firewalld.service"


def command(action, zone="", scope="", value=""):
    """Never elevate plugin code. Only fixed system binaries can be run by Polkit."""
    system = {
        "start": ["start"], "stop": ["stop"],
        "enable": ["enable", "--now"], "disable": ["disable", "--now"]
    }
    if action in system and not (zone or scope or value):
        return ["/usr/bin/pkexec", "/usr/bin/systemctl", *system[action], UNIT]
    base = ["/usr/bin/firewall-cmd"]
    if action == "reload" and not (zone or scope or value):
        return base + ["--reload"]
    if not re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9_.-]{0,126}", zone):
        raise ValueError("Invalid zone")
    if action == "default" and not (scope or value):
        return base + ["--set-default-zone=" + zone]
    if scope not in ("runtime", "permanent"):
        raise ValueError("Invalid scope")
    if action in ("add-port", "remove-port"):
        match = re.fullmatch(r"([1-9][0-9]{0,4})(?:-([1-9][0-9]{0,4}))?/(tcp|udp)", value)
        if not match or not int(match[1]) <= int(match[2] or match[1]) <= 65535:
            raise ValueError("Use a port or ascending range between 1 and 65535")
    elif action in ("add-service", "remove-service"):
        if not re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9_.+-]{0,126}", value):
            raise ValueError("Invalid service")
    else:
        raise ValueError("Unsupported operation")
    if scope == "permanent":
        base.append("--permanent")
    return base + ["--zone=" + zone, "--" + action + "=" + value]


def apply(args):
    try:
        result = subprocess.run(command(*args), capture_output=True, text=True,
                                timeout=310, stdin=subprocess.DEVNULL)
        if result.returncode:
            message = (result.stderr or result.stdout).strip() or "Authorization cancelled"
            return {"error": message[:500]}
        return {"success": True}
    except (ValueError, OSError, subprocess.TimeoutExpired) as exc:
        return {"error": str(exc)[:500]}


def rules(data):
    return {"services": sorted(data.get("services", [])),
            "ports": sorted(f"{port}/{proto}" for port, proto in data.get("ports", []))}


def snapshot(bus):
    import dbus

    def interface(owner, path, name):
        return dbus.Interface(bus.get_object(owner, path, introspect=False), name)

    manager = interface("org.freedesktop.systemd1", "/org/freedesktop/systemd1",
                        "org.freedesktop.systemd1.Manager")
    try:
        boot = str(manager.GetUnitFileState(UNIT, timeout=5))
    except dbus.DBusException:
        boot = "unknown"
    # Address only an existing owner so a read never activates a stopped firewall.
    if not bus.name_has_owner(NAME):
        try:
            unit = manager.GetUnit(UNIT, timeout=5)
            props = interface("org.freedesktop.systemd1", unit, "org.freedesktop.DBus.Properties")
            state = str(props.Get("org.freedesktop.systemd1.Unit", "ActiveState", timeout=5))
        except dbus.DBusException:
            state = "inactive" if boot != "unknown" else "unavailable"
        return {"state": "stopped" if state == "inactive" else state, "boot": boot,
                "serviceAction": "start" if state in ("inactive", "failed") else None}
    owner = bus.get_name_owner(NAME)
    props = interface(owner, PATH, "org.freedesktop.DBus.Properties")
    state = str(props.Get(NAME, "state", timeout=30)).lower()
    data = {"state": state, "boot": boot,
            "serviceAction": "stop" if state in ("running", "failed") else None}
    if state != "running":
        return data
    fw = interface(owner, PATH, NAME)
    zones = interface(owner, PATH, NAME + ".zone")
    data.update(default=fw.getDefaultZone(timeout=5), active=zones.getActiveZones(timeout=5),
                services=sorted(fw.listServices(timeout=5)),
                runtime={z: rules(zones.getZoneSettings2(z, timeout=5))
                         for z in sorted(zones.getZones(timeout=5))})
    try:
        config = interface(owner, PATH + "/config", NAME + ".config")
        permanent = {}
        for zone in sorted(config.getZoneNames(timeout=5)):
            obj = interface(owner, config.getZoneByName(zone, timeout=5), NAME + ".config.zone")
            permanent[zone] = rules(obj.getSettings2(timeout=5))
        data["permanent"] = permanent
    except dbus.DBusException as exc:
        data["permanentError"] = str(exc)[:300]
    return data


def monitor(watch):
    import dbus
    from dbus.mainloop.glib import DBusGMainLoop
    from gi.repository import GLib

    DBusGMainLoop(set_as_default=True)
    bus = dbus.SystemBus()
    loop = GLib.MainLoop()
    pending = None

    def refresh():
        nonlocal pending
        pending = None
        try:
            data = snapshot(bus)
        except dbus.DBusException as exc:
            data = {"state": "unknown", "error": str(exc)[:300]}
        print(json.dumps(data), flush=True)
        return False

    def schedule(*_):
        nonlocal pending
        if pending is None:
            pending = GLib.timeout_add(400, refresh)

    def request(stream, condition):
        if condition & GLib.IO_HUP or not stream.readline():
            loop.quit()
            return False
        schedule()
        return True

    if watch:
        bus.add_signal_receiver(schedule, signal_name="NameOwnerChanged",
                                dbus_interface="org.freedesktop.DBus", arg0=NAME)
        bus.add_signal_receiver(schedule, bus_name=NAME)
        bus.add_signal_receiver(schedule, signal_name="PropertiesChanged",
                                dbus_interface="org.freedesktop.DBus.Properties",
                                path="/org/freedesktop/systemd1/unit/firewalld_2eservice",
                                arg0="org.freedesktop.systemd1.Unit")
        bus.add_signal_receiver(schedule, signal_name="UnitFilesChanged",
                                dbus_interface="org.freedesktop.systemd1.Manager")
        GLib.io_add_watch(sys.stdin, GLib.PRIORITY_DEFAULT, GLib.IO_IN | GLib.IO_HUP, request)
    refresh()
    if watch:
        loop.run()


if __name__ == "__main__":
    if sys.argv[1:] in (["read"], ["watch"]):
        monitor(sys.argv[1] == "watch")
    elif len(sys.argv) == 6 and sys.argv[1] == "apply":
        print(json.dumps(apply(sys.argv[2:])))
    else:
        sys.exit("Expected read, watch or apply and four arguments")
