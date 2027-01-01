import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import qs.Common
import qs.Widgets
import qs.DCommon.Widgets
import qs.Modals.Common

DFloatingWindow {
    id: win
    required property var backend
    readonly property var state: backend.snapshot
    property int page: 0
    readonly property bool nativeMode: backend.useNative
    onNativeModeChanged: page = 0
    property string chosen: ""
    property string scope: "runtime"
    readonly property var zones: Object.keys(state[scope] || {})
    readonly property string zone: zones.includes(chosen) ? chosen : zones.includes(state.default) ? state.default : zones[0] || ""
    readonly property var rules: state[scope]?.[zone] || {services: [], ports: []}
    readonly property bool writable: backend.active && !backend.busy && !!zone
    readonly property bool canStop: state.serviceAction === "stop"
    readonly property bool atBoot: state.boot === "enabled"
    readonly property string scopeLabel: scope === "runtime" ? t("Runtime") : t("Permanent")

    title: t("Firewall Companion")
    implicitWidth: fittedWidth(56 * Theme.fontSizeMedium)
    implicitHeight: fittedHeight(54 * Theme.fontSizeMedium)
    minimumSize: fittedMinimumSize(38 * Theme.fontSizeMedium, 30 * Theme.fontSizeMedium)
    visible: false
    onClosed: visible = false
    onVisibleChanged: {
        if (!visible) {
            confirm.close();
            return;
        }
        if (!backend.busy && backend.monitor)
            backend.refresh();
    }

    function t(s) { return I18n.trFor("firewallGui", s); }
    function ask(change, title, body, danger = false) {
        const original = state;
        confirm.showWithOptions({
            title: title, message: body, danger: danger, confirmText: t("Apply"),
            onConfirm: () => {
                if (original !== state || backend.busy) {
                    backend.feedback = t("Firewall refreshed. Review the change again.");
                    backend.failed = true;
                    return;
                }
                backend.apply(change);
            }
        });
    }
    function edit(action, value) {
        const adding = action.startsWith("add-");
        const title = adding ? t("Allow %1 in %2?") : t("Remove %1 from %2?");
        const note = scope === "runtime" ? t("Applies immediately until reload or restart.")
                                         : t("Changes saved rules only. Takes effect on reload or restart.");
        ask({action: action, zone: zone, scope: scope, value: value},
            title.arg(value).arg(zone), scopeLabel + " · " + note, true);
    }

    component Heading: StyledText {
        font.pixelSize: Theme.fontSizeLarge
        font.weight: Theme.fontWeightMedium
        color: Theme.primary
        topPadding: Theme.spacingS
    }
    component Hint: StyledText {
        width: parent.width
        color: Theme.surfaceVariantText
        wrapMode: Text.Wrap
    }
    component Card: Rectangle {
        default property alias items: contents.data
        width: parent.width
        implicitHeight: contents.implicitHeight + 2 * Theme.spacingL
        radius: Theme.cornerRadiusM
        color: Theme.surfaceContainerHigh
        Column {
            id: contents
            width: parent.width - Theme.spacingL * 2
            x: Theme.spacingL
            y: Theme.spacingL
            spacing: Theme.spacingM
        }
    }

    FocusScope {
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: win.visible = false
        DWindowHeader {
            id: header
            anchors.top: parent.top
            width: parent.width
            controls: controls
            title: win.title
            onCloseRequested: win.visible = false
            DRefreshButton {
                busy: win.backend.busy
                onClicked: win.backend.refresh()
            }
        }
        ColumnLayout {
            anchors.top: header.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: Theme.windowInset
            spacing: Theme.spacingM
            RowLayout {
                Layout.fillWidth: true
                StyledText {
                    Layout.fillWidth: true
                    font.pixelSize: Theme.fontSizeLarge
                    font.weight: Theme.fontWeightMedium
                    color: win.backend.active ? Theme.primary : Theme.surfaceText
                    text: win.backend.statusText + (win.backend.zones ? "  ·  " + win.backend.zones : "")
                }
                StyledText {
                    color: Theme.surfaceVariantText
                    text: win.t("At boot") + "  ·  " + (win.state.boot || "—")
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.spacingS
                Repeater {
                    model: win.nativeMode ? [win.t("Service"), win.t("Activity")] : [win.t("Overview"), win.t("Rules"), win.t("Activity")]
                    DButton {
                        required property int index
                        required property string modelData
                        Layout.fillWidth: true
                        text: modelData
                        variant: win.page === targetPage ? "filled" : "tonal"
                        readonly property int targetPage: win.nativeMode && index === 1 ? 2 : index
                        onClicked: { win.page = targetPage; view.contentY = 0; }
                    }
                }
            }
            StyledText {
                Layout.fillWidth: true
                visible: !!text
                color: win.backend.failed || win.state.error || win.state.permanentError ? Theme.error : Theme.primary
                wrapMode: Text.Wrap
                text: win.backend.changing ? win.t("Waiting for authorization or completion…") :
                      [win.state.error, win.state.permanentError, win.backend.checking ? win.t("Refreshing…") : win.backend.feedback].filter(Boolean).join("\n")
            }
            DFlickable {
                id: view
                Layout.fillHeight: true
                Layout.fillWidth: true
                clip: true
                contentWidth: width
                contentHeight: body.implicitHeight + Theme.spacingL
                Column {
                    id: body
                    width: view.width - Theme.spacingS
                    spacing: Theme.spacingM

                    Card {
                        visible: win.page === 0
                        Heading { text: win.t("Firewall service") }
                        Hint { text: win.t("Stopping firewalld can expose listening services. Changes require system authorization.") }
                        Flow {
                            width: parent.width
                            spacing: Theme.spacingS
                            enabled: !win.backend.busy && !!win.state.serviceAction
                            DButton {
                                text: win.canStop ? win.t("Stop now") : win.t("Start now")
                                danger: win.canStop
                                onClicked: win.ask({action: win.state.serviceAction}, text,
                                    win.canStop ? win.t("Stop firewalld now? Boot settings will stay unchanged. Active connections may be affected.")
                                                       : win.t("Start firewalld with saved rules? Boot settings will stay unchanged."), win.canStop)
                            }
                            DButton {
                                text: win.atBoot ? win.t("Disable and stop") : win.t("Enable and start")
                                variant: "outlined"
                                danger: win.atBoot
                                enabled: ["enabled", "disabled"].includes(win.state.boot)
                                onClicked: win.ask({action: win.atBoot ? "disable" : "enable"}, text,
                                    win.atBoot ? win.t("Stop firewalld now and disable automatic startup? Your computer may remain exposed after reboot.")
                                               : win.t("Start firewalld now and enable it at boot?"), win.atBoot)
                            }
                            DButton {
                                visible: !win.nativeMode
                                text: win.t("Reload rules")
                                enabled: win.backend.active
                                variant: "tonal"
                                onClicked: win.ask({action: "reload"}, text, win.t("Replace runtime rules in every zone with saved rules? Unsaved changes will be lost."), true)
                            }
                        }
                    }

                    Card {
                        visible: win.page === 0 && win.backend.active
                        Heading { text: win.t("Active zones") }
                        Hint {
                            visible: !win.backend.zones
                            text: win.t("No active interface or source assignments.")
                        }
                        Repeater {
                            model: Object.keys(win.state.active || {})
                            StyledText {
                                required property string modelData
                                width: parent.width
                                readonly property var links: win.state.active?.[modelData]
                                text: modelData + "   ·   " + (links?.interfaces || []).concat(links?.sources || []).join(", ")
                            }
                        }
                        Hint {
                            visible: win.nativeMode
                            text: win.t("Default zone") + "   ·   " + (win.state.default || "—")
                        }
                        Hint {
                            visible: win.nativeMode && !!win.state.locked
                            text: win.t("Rule alerts are paused while DMS hides locked rules.")
                        }
                        DButton {
                            visible: win.nativeMode
                            width: parent.width
                            text: win.t("Open firewall settings")
                            iconName: "open_in_new"
                            onClicked: win.backend.openRules()
                        }
                        Heading { visible: !win.nativeMode; text: win.t("Default zone") }
                        DDropdown {
                            visible: !win.nativeMode
                            text: win.t("Unassigned connections")
                            options: Object.keys(win.state.runtime || {})
                            currentValue: win.state.default || ""
                            enabled: !win.backend.busy
                            onValueChanged: value => {
                                currentValue = Qt.binding(() => win.state.default || "");
                                if (value !== win.state.default)
                                    win.ask({action: "default", zone: value}, win.t("Use %1 as the default?").arg(value),
                                        win.t("Applies immediately and persists after reboot. Connections using the default may gain or lose access."), true);
                            }
                        }
                    }

                    Hint {
                        visible: !win.nativeMode && win.page === 1 && !win.backend.active
                        text: win.t("Start firewalld to manage rules.")
                    }
                    Card {
                        visible: !win.nativeMode && win.page === 1 && win.backend.active
                        DDropdown {
                            text: win.t("Configuration")
                            options: [win.t("Runtime"), win.t("Permanent")]
                            optionValues: ["runtime", "permanent"]
                            currentValue: win.scope
                            onValueChanged: value => win.scope = value
                        }
                        Hint {
                            text: win.scope === "runtime" ? win.t("Changes take effect now and expire on reload or restart.")
                                                          : win.t("Saved rules apply on reload or restart. Runtime rules stay unchanged.")
                        }
                        DDropdown {
                            text: win.t("Zone to edit")
                            options: win.zones
                            currentValue: win.zone
                            onValueChanged: value => {
                                win.chosen = value;
                                currentValue = Qt.binding(() => win.zone);
                            }
                        }
                    }
                    Loader {
                        width: parent.width
                        active: !win.nativeMode && win.page === 1 && win.backend.active && !!win.zone
                        sourceComponent: Component { FirewallRules { editor: win } }
                    }
                    Card {
                        visible: win.page === 2
                        Heading { text: win.t("Recent activity") }
                        Hint { text: win.backend.events.join("\n") || win.t("No changes observed this session.") }
                        Heading { text: win.t("firewalld journal") }
                        DButton {
                            iconName: "refresh"
                            text: win.t("Read last 30 entries")
                            variant: "tonal"
                            enabled: !logs.running
                            onClicked: logs.running = true
                        }
                        Hint {
                            isMonospace: true
                            text: logs.output
                            visible: !!text
                            font.pixelSize: Theme.fontSizeSmall
                        }
                    }
                }
            }
        }
    }

    Process {
        id: logs
        property string output: ""
        command: ["journalctl", "-b", "-u", "firewalld.service", "-n", "30", "--no-pager", "-q", "-o", "short-iso"]
        stdout: StdioCollector {
            onStreamFinished: logs.output = text.trim() || win.t("No readable journal entries for this boot.")
        }
    }
    FloatingWindowControls { id: controls; targetWindow: win }
    ConfirmDialogOverlay { id: confirm }
}
