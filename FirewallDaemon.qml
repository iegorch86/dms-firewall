import "ui" as UI
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import qs.Modules.Plugins

PluginComponent {
    id: root
    readonly property string script: (pluginService?.getPluginPath(pluginId) || "") + "/firewall.py"
    readonly property bool monitor: pluginData.monitor ?? true
    readonly property bool alerts: pluginData.alerts ?? true
    readonly property bool watching: monitor || manager.visible
    property bool initialized: false
    property bool checking: false
    property var snapshot: ({state: "checking"})
    property var events: []
    property string feedback: ""
    property bool failed: false
    property bool changing: false
    property double lastBlock: 0
    readonly property bool busy: changing || checking
    readonly property bool active: snapshot.state === "running"
    readonly property string zones: Object.keys(snapshot.active || {}).join(", ")
    readonly property string statusText: {
        switch (snapshot.state) {
        case "running": return t("Running");
        case "stopped": return t("Stopped");
        case "checking": return t("Checking firewall…");
        case "failed": return t("Startup failed");
        case "activating": return t("Starting…");
        case "deactivating": return t("Stopping…");
        default: return t("Status unavailable");
        }
    }

    function t(s) { return I18n.trFor("firewallGui", s); }
    function openManager() { manager.visible = true; }
    function record(category, message, warning = false) {
        events = [new Date().toLocaleTimeString(Qt.locale(), Locale.ShortFormat) + "   " + message].concat(events).slice(0, 50);
        if (!alerts || !(pluginData[category] ?? (category !== "blocked")))
            return;
        if (pluginData.toasts ?? false) {
            if (warning)
                ToastService.showWarning(t("Firewall"), message);
            else
                ToastService.showInfo(t("Firewall"), message);
        }
        if (pluginData.desktop ?? true) {
            const hint = pluginData.sound ? "string:sound-name:dialog-information" : "boolean:suppress-sound:true";
            Quickshell.execDetached([Proc.dmsBin, "notify", "-a", "DMS Firewall", "-i", "security-high", "-h", hint, "--", t("Firewall"), message]);
        }
    }
    function accept(next) {
        checking = false;
        const old = snapshot;
        snapshot = next;
        if (next.error && next.error !== old.error)
            record("errors", next.error, true);
        if (next.permanentError && next.permanentError !== old.permanentError)
            record("errors", next.permanentError, true);
        if (["failed", "unavailable"].includes(next.state) && old.state !== next.state)
            record("errors", statusText, true);
        if (old.state === "checking" && next.state === "stopped")
            record("stopped", t("Firewall is stopped"), true);
        if (old.state === "checking")
            return;
        if (old.state !== next.state && (active || next.state === "stopped"))
            record(active ? "started" : "stopped", statusText, !active);
        if (!active || old.state !== "running")
            return;
        if (old.default !== next.default || JSON.stringify(old.active) !== JSON.stringify(next.active))
            record("zoneChanges", t("Zones changed") + " · " + (zones || next.default));
        if (JSON.stringify(old.runtime) !== JSON.stringify(next.runtime) ||
                (old.permanent && next.permanent && JSON.stringify(old.permanent) !== JSON.stringify(next.permanent)))
            record("rules", t("Service or port rules changed"));
    }
    function refresh() {
        if (!initialized || changing)
            return;
        if (reader.running) {
            if (reader.continuous) {
                checking = true;
                reader.write("refresh\n");
            } else {
                reader.again = true;
            }
            return;
        }
        checking = true;
        reader.continuous = watching;
        reader.command = ["/usr/bin/python3", "-I", script, watching ? "watch" : "read"];
        reader.running = true;
    }
    function apply(change) {
        if (busy || !change)
            return;
        feedback = "";
        changing = true;
        writer.exitedCode = null;
        writer.response = null;
        writer.command = ["/usr/bin/python3", "-I", script, "apply", change.action,
                          change.zone || "", change.scope || "", change.value || ""];
        writer.running = true;
    }

    Component.onCompleted: Qt.callLater(() => { initialized = true; refresh(); })
    onWatchingChanged: {
        if (!initialized)
            return;
        if (!watching && reader.continuous && reader.running) {
            reader.stopping = true;
            reader.running = false;
        } else if (watching) {
            refresh();
        }
    }

    Process {
        id: reader
        property bool continuous: false
        property bool stopping: false
        property bool again: false
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => {
                try {
                    root.accept(JSON.parse(line));
                } catch (e) {
                    root.accept({state: "unknown", error: String(e)});
                }
            }
        }
        onExited: code => {
            root.checking = false;
            if (!stopping && (code !== 0 || continuous))
                root.accept({state: "unknown", error: root.t("Reader stopped. Check Python, dbus and PyGObject.")});
            const restart = again || (stopping && root.watching);
            stopping = false;
            again = false;
            if (restart)
                Qt.callLater(root.refresh);
        }
    }
    Process {
        id: writer
        property var response: null
        property var exitedCode: null
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    writer.response = JSON.parse(text);
                } catch (e) {
                    writer.response = {};
                }
                writer.finish();
            }
        }
        onExited: code => {
            exitedCode = code;
            finish();
        }
        function finish() {
            if (exitedCode === null || response === null)
                return;
            root.changing = false;
            root.failed = exitedCode !== 0 || !response.success;
            root.feedback = root.failed ? (response.error || root.t("Change failed")) : root.t("Change applied");
            if (root.failed)
                root.record("errors", root.feedback, true);
            else
                root.events = [new Date().toLocaleTimeString(Qt.locale(), Locale.ShortFormat) + "   " + root.feedback].concat(root.events).slice(0, 50);
            Qt.callLater(root.refresh);
        }
    }
    Process {
        running: root.initialized && root.monitor && root.alerts && !!root.pluginData.blocked
        command: ["journalctl", "-k", "-f", "-n", "0", "-q", "-o", "cat", "--grep=_(DROP|REJECT):.*IN="]
        stdout: SplitParser {
            onRead: line => {
                const now = Date.now();
                if (now - root.lastBlock < 60000)
                    return;
                root.lastBlock = now;
                root.record("blocked", root.t("Blocked traffic logged by the kernel"), true);
            }
        }
        onExited: code => {
            if (code !== 0 && root.pluginData.blocked && root.monitor && root.alerts)
                root.record("errors", root.t("Cannot read kernel logs"), true);
        }
    }
    UI.FirewallWindow {
        id: manager
        backend: root
    }
    IpcHandler {
        target: "firewallGui"
        function open(): void { root.openManager(); }
        function status(): string { return root.snapshot.state + " " + root.zones; }
    }
}
