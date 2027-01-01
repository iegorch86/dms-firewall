import QtQuick
import qs.Common
import qs.Modules.Plugins
import qs.DCommon.Widgets

PluginSettings {
    id: root
    pluginId: "firewallGui"

    function t(s) { return I18n.trFor("firewallGui", s); }

    DButton {
        width: parent.width
        text: root.t("Service and activity")
        iconName: "security"
        enabled: !!root.pluginService?.pluginDaemonInstances[root.pluginId]
        onClicked: root.pluginService.pluginDaemonInstances[root.pluginId].openManager()
    }

    DButton {
        width: parent.width
        text: root.t("Firewall settings")
        iconName: "open_in_new"
        variant: "tonal"
        visible: !!root.pluginService?.pluginDaemonInstances[root.pluginId]?.useNative
        onClicked: root.pluginService.pluginDaemonInstances[root.pluginId].openRules()
    }

    ToggleSetting {
        settingKey: "showPanel"
        label: root.t("Show the bar widget")
        description: root.t("Add DMS Firewall to a bar in DMS settings to choose its position.")
        defaultValue: true
    }

    ToggleSetting {
        settingKey: "showZone"
        label: root.t("Show active zones beside the shield")
        defaultValue: false
    }

    ToggleSetting {
        settingKey: "monitor"
        label: root.t("Monitor in the background")
        description: root.t("Follow firewalld events while the management window is closed.")
        defaultValue: true
    }

    ToggleSetting {
        settingKey: "alerts"
        label: root.t("Enable alerts")
        description: root.t("Activity stays available in the firewall window even with alerts off.")
        defaultValue: true
    }

    ToggleSetting {
        settingKey: "desktop"
        label: root.t("Desktop notifications")
        description: root.t("DMS controls banner visibility and Do Not Disturb.")
        defaultValue: true
    }

    ToggleSetting {
        settingKey: "sound"
        label: root.t("Request a sound for desktop notifications")
        defaultValue: false
    }

    ToggleSetting {
        settingKey: "toasts"
        label: root.t("Show extra DMS popups")
        defaultValue: false
    }

    ToggleSetting {
        settingKey: "stopped"
        label: root.t("Firewall stopped")
        defaultValue: true
    }

    ToggleSetting {
        settingKey: "started"
        label: root.t("Firewall started")
        defaultValue: true
    }

    ToggleSetting {
        settingKey: "zoneChanges"
        label: root.t("Default zone or network changed")
        defaultValue: true
    }

    ToggleSetting {
        settingKey: "rules"
        label: root.t("Service or port rules changed")
        description: root.t("DMS reports rule changes only while rules are visible.")
        defaultValue: true
    }

    ToggleSetting {
        settingKey: "errors"
        label: root.t("Errors and failed changes")
        defaultValue: true
    }

    ToggleSetting {
        settingKey: "blocked"
        label: root.t("Blocked traffic")
        description: root.t("Requires monitoring, existing deny logging and journal access. At most one alert per minute.")
        defaultValue: false
    }
}
