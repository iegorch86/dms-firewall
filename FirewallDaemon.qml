import "CompanionUI" as UI
import "CompanionUI/Native.js" as Native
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
    readonly property var service: typeof FirewallService === "undefined" ? null : FirewallService
    readonly property bool useNative: !!service?.available
    readonly property bool connected: DMSService.isConnected
    readonly property bool subscribed: initialized && (watching || checking) && useNative
    property bool held: false
    property string boot: "unknown"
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
    function openRules() {
        if (useNative) {
            manager.visible = false;
            PopoutService.openSettingsWithTab("network_firewall");
        } else {
            manager.page = 1;
            openManager();
        }
    }
    function syncSubscription() {
        if (held === subscribed)
            return;
        held = subscribed;
        service.refCount += held ? 1 : -1;
    }
    function readNative() {
        if (!useNative || !initialized || !connected)
            return;
        checking = true;
        syncSubscription();
        initialTimeout.restart();
        if (!bootReader.running)
            bootReader.running = true;
        readService();
    }
    function readService() {
        if (!subscribed || !service.backend)
            return;
        initialTimeout.stop();
        const next = Native.snapshot({
            backend: service.backend, installed: service.installed, active: service.active,
            locked: service.locked, conflict: service.conflict, error: service.stateError,
            zones: service.zones, defaultZone: service.defaultZone
        }, boot);
        next.native = true;
        accept(next);
    }
    Timer {
        id: initialTimeout
        interval: 30000
        onTriggered: {
            if (root.useNative && root.checking)
                root.accept({state: "unknown", error: root.t("DMS firewall status timed out")});
        }
    }
    Connections {
        target: DMSService
        enabled: root.subscribed
        ignoreUnknownSignals: true
        function onFirewallStateUpdate(data) {
            Qt.callLater(root.readService);
        }
    }
    Process {
        id: bootReader
        command: ["/usr/bin/systemctl", "is-enabled", "firewalld.service"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.boot = text.trim() || "unknown";
                if (root.useNative && root.snapshot.boot !== root.boot)
                    root.snapshot = Object.assign({}, root.snapshot, {boot: root.boot});
            }
        }
    }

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
        if (Native.rulesChanged(old, next))
            record("rules", t("Service or port rules changed"));
    }
    function refresh() {
        if (!initialized || changing)
            return;
        if (useNative) {
            readNative();
            return;
        }
        if (!connected)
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
        if (useNative && !["start", "stop", "enable", "disable"].includes(change.action))
            return;
        feedback = "";
        changing = true;
        writer.exitedCode = null;
        writer.response = null;
        writer.command = ["/usr/bin/python3", "-I", script, "apply", change.action,
                          change.zone || "", change.scope || "", change.value || ""];
        writer.running = true;
    }

    Component.onCompleted: Qt.callLater(() => { initialized = true; syncSource(); })
    Component.onDestruction: {
        if (held && service) {
            held = false;
            service.refCount--;
        }
    }
    onSubscribedChanged: Qt.callLater(syncSubscription)
    onWatchingChanged: Qt.callLater(syncSource)
    onUseNativeChanged: Qt.callLater(syncSource)
    onConnectedChanged: Qt.callLater(syncSource)
    function syncSource() {
        if (!initialized)
            return;
        syncSubscription();
        if (reader.running && (useNative || !connected || !watching)) {
            reader.stopping = true;
            reader.running = false;
        }
        if (!useNative)
            initialTimeout.stop();
        if (!connected) {
            checking = false;
            snapshot = {state: "unknown"};
        } else if (watching || snapshot.state === "checking" || !!snapshot.native !== useNative) {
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
                    if (!root.useNative && !reader.stopping)
                        root.accept(JSON.parse(line));
                } catch (e) {
                    root.accept({state: "unknown", error: String(e)});
                }
            }
        }
        onExited: code => {
            if (!root.useNative)
                root.checking = false;
            if (!root.useNative && !stopping && (code !== 0 || continuous))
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
        function rules(): void { root.openRules(); }
        function source(): string { return root.useNative ? "DMS" : "legacy"; }
        function status(): string { return root.snapshot.state + " " + root.zones; }
    }
}
