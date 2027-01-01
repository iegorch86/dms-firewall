import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Plugins

PluginComponent {
    id: root
    layerNamespacePlugin: "firewall-gui"
    readonly property var backend: pluginService?.pluginDaemonInstances[pluginId] ?? null
    readonly property bool shown: pluginData.showPanel ?? true
    readonly property bool healthy: backend?.active ?? false

    function t(s) { return I18n.trFor("firewallGui", s); }
    function syncVisibility() {
        if (shown)
            clearVisibilityOverride();
        else
            setVisibilityOverride(false);
    }
    Component.onCompleted: syncVisibility()
    onShownChanged: syncVisibility()
    onInteractionActiveChanged: {
        if (interactionActive && backend && !backend.busy)
            backend.refresh();
    }

    pillIcon: healthy ? "shield" : backend?.snapshot.state === "stopped" ? "gpp_bad" : "gpp_maybe"
    pillText: pluginData.showZone ? (backend?.zones || backend?.statusText || "") : ""
    pillActive: healthy
    pillSpinning: backend?.checking ?? false
    popoutWidth: Theme.buttonHeightM * 6.5
    popoutContent: Component {
        PopoutComponent {
            headerText: root.t("Firewall")
            detailsText: root.backend?.statusText || root.t("Waiting for the firewall plugin")
            headerActions: Component {
                DRefreshButton {
                    busy: root.backend?.busy ?? false
                    enabled: !!root.backend && !busy
                    onClicked: root.backend.refresh()
                }
            }
            Column {
                width: parent.width
                spacing: Theme.spacingM
                StyledText {
                    width: parent.width
                    visible: root.healthy
                    text: root.t("Active zones") + "   " + (root.backend?.zones || "—")
                }
                StyledText {
                    width: parent.width
                    visible: root.healthy
                    text: root.t("Default zone") + "   " + (root.backend?.snapshot.default || "—")
                    color: Theme.surfaceVariantText
                }
                DButton {
                    width: parent.width
                    iconName: "tune"
                    text: root.backend?.useNative ? root.t("Firewall settings") : root.t("Manage firewall")
                    enabled: !!root.backend
                    onClicked: root.runAfterPopoutClosed(() => root.backend?.useNative ? root.backend.openRules() : root.backend?.openManager())
                }
                DButton {
                    visible: root.backend?.useNative ?? false
                    width: parent.width
                    variant: "tonal"
                    text: root.t("Service and activity")
                    onClicked: root.runAfterPopoutClosed(() => root.backend?.openManager())
                }
            }
        }
    }
}
