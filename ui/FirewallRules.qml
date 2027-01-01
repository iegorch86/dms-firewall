import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.DCommon.Widgets

Column {
    id: root
    required property var editor
    property string service: ""
    property string protocol: "tcp"
    readonly property string portValue: port.text.trim() + "/" + protocol
    readonly property bool validPort: {
        const m = /^([1-9][0-9]{0,4})(?:-([1-9][0-9]{0,4}))?$/.exec(port.text.trim());
        return !!m && Number(m[1]) <= Number(m[2] || m[1]) && Number(m[2] || m[1]) <= 65535;
    }
    spacing: Theme.spacingM

    function t(s) { return I18n.trFor("firewallGui", s); }

    component RuleList: Column {
        id: list
        required property var values
        required property string kind
        width: parent.width
        spacing: Theme.spacingXS
        StyledText {
            visible: !list.values.length
            text: root.t("None configured")
            color: Theme.surfaceVariantText
        }
        Repeater {
            model: list.values
            Rectangle {
                id: entry
                required property string modelData
                width: list.width
                height: remove.implicitHeight + Theme.spacingS
                color: Theme.surfaceContainerHigh
                radius: Theme.cornerRadiusM
                StyledText {
                    anchors.left: parent.left
                    anchors.leftMargin: Theme.spacingL
                    anchors.right: remove.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: entry.modelData
                }
                DButton {
                    id: remove
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.spacingS
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.t("Remove")
                    danger: true
                    variant: "text"
                    enabled: root.editor.writable && (list.kind !== "port" || /\/(tcp|udp)$/.test(entry.modelData))
                    onClicked: root.editor.edit("remove-" + list.kind, entry.modelData)
                }
            }
        }
    }

    StyledText {
        text: root.t("Allowed services")
        font.pixelSize: Theme.fontSizeLarge
        color: Theme.primary
    }
    RowLayout {
        width: parent.width
        DDropdown {
            Layout.fillWidth: true
            Layout.preferredWidth: Theme.buttonHeightM * 4
            options: root.editor.state.services || []
            currentValue: root.service
            emptyText: root.t("Select a service")
            enableFuzzySearch: true
            onValueChanged: value => root.service = value
        }
        DButton {
            text: root.t("Allow service")
            enabled: root.editor.writable && !!root.service && !root.editor.rules.services.includes(root.service)
            onClicked: root.editor.edit("add-service", root.service)
        }
    }
    RuleList { kind: "service"; values: root.editor.rules.services }
    StyledText {
        text: root.t("Open ports")
        font.pixelSize: Theme.fontSizeLarge
        color: Theme.primary
    }
    RowLayout {
        width: parent.width
        DTextField {
            id: port
            Layout.fillWidth: true
            placeholderText: root.t("Port or range")
            maximumLength: 11
            isError: !!text && !root.validPort
        }
        DDropdown {
            options: ["TCP", "UDP"]
            optionValues: ["tcp", "udp"]
            currentValue: root.protocol
            dropdownWidth: Theme.buttonHeightM * 3
            onValueChanged: value => root.protocol = value
        }
        DButton {
            text: root.t("Open port")
            enabled: root.editor.writable && root.validPort && !root.editor.rules.ports.includes(root.portValue)
            onClicked: root.editor.edit("add-port", root.portValue)
        }
    }
    StyledText {
        width: parent.width
        text: root.t("Use 1–65535, for example 8080 or 8000-8010. This list covers explicit ports only. Services and other rules can also allow traffic.")
        color: Theme.surfaceVariantText
        font.pixelSize: Theme.fontSizeSmall
    }
    RuleList { kind: "port"; values: root.editor.rules.ports }
}
