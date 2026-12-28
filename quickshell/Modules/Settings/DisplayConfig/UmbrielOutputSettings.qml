pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets

SettingsCard {
    id: root

    property string outputName: ""
    property var outputData: null
    readonly property bool isDisabled: DisplayConfigState.isUmbrielOutputDisabled(outputName)
    readonly property bool offElsewhere: DisplayConfigState.isUmbrielOutputOffElsewhere(outputName)
    readonly property bool vrrSupported: DisplayConfigState.outputs[outputName]?.vrr_supported ?? false

    title: I18n.tr("Compositor", "noun, wayland compositor, section title and launcher logo option fallback")
    collapsible: true
    expanded: false

    SettingsToggleRow {
        settingKey: "displayUmbrielDisabled"
        text: I18n.tr("Disable output")
        enabled: !root.offElsewhere && (checked || DisplayConfigState.canDisableOutput())
        description: {
            if (root.offElsewhere)
                return I18n.tr("Turned off by config.toml or an output-disable command", "Umbriel disabled output toggle, why it cannot be turned back on here");
            if (checked || DisplayConfigState.canDisableOutput())
                return "";
            return Object.keys(DisplayConfigState.outputs).length <= 1 ? I18n.tr("Cannot disable the only output") : I18n.tr("At least one output must remain enabled");
        }
        checked: root.isDisabled
        onToggled: checked => DisplayConfigState.setUmbrielSetting(root.outputName, "disabled", checked)
    }

    SettingsDropdownRow {
        readonly property var values: [null, "disabled", "always", "fullscreen", "fullscreen_any"]
        readonly property var labels: [I18n.tr("Default"), I18n.tr("Off"), I18n.tr("On", "adjective, enabled state"), I18n.tr("Fullscreen only"), I18n.tr("Any fullscreen window", "Umbriel variable refresh rate option")]

        visible: root.vrrSupported
        enabled: !root.isDisabled
        settingKey: "displayUmbrielVrr"
        text: I18n.tr("Variable refresh rate")
        options: labels
        currentValue: labels[Math.max(0, values.indexOf(DisplayConfigState.getUmbrielSetting(root.outputName, "vrr")))]
        onValueChanged: value => DisplayConfigState.setUmbrielSetting(root.outputName, "vrr", values[labels.indexOf(value)])
    }

    SettingsDropdownRow {
        readonly property var values: [null, "off", "on", "auto", "fullscreen"]
        readonly property var labels: [I18n.tr("Default"), I18n.tr("Off"), I18n.tr("On", "adjective, enabled state"), I18n.tr("Auto"), I18n.tr("Fullscreen only")]

        enabled: !root.isDisabled
        settingKey: "displayUmbrielHdr"
        text: I18n.tr("HDR", "high dynamic range abbreviation, display setting name")
        options: labels
        currentValue: labels[Math.max(0, values.indexOf(DisplayConfigState.getUmbrielSetting(root.outputName, "hdr")))]
        onValueChanged: value => DisplayConfigState.setUmbrielSetting(root.outputName, "hdr", values[labels.indexOf(value)])
    }

    SettingsToggleRow {
        enabled: !root.isDisabled
        settingKey: "displayUmbrielTearing"
        text: I18n.tr("Tearing", "display setting, allows screen tearing for lower latency")
        checked: DisplayConfigState.getUmbrielSetting(root.outputName, "tearing") === true
        onToggled: checked => DisplayConfigState.setUmbrielSetting(root.outputName, "tearing", checked)
    }

    SettingsDropdownRow {
        id: workspacesRow

        readonly property var setting: DisplayConfigState.getUmbrielSetting(root.outputName, "workspaces")
        // "global" shows as an empty list: it holds only names declared elsewhere.
        readonly property bool named: Array.isArray(setting) || setting === "global"
        readonly property var names: Array.isArray(setting) ? setting : []
        readonly property var values: [null, "dynamic", "fixed", "named"]
        readonly property var labels: [I18n.tr("Default"), I18n.tr("Dynamic", "Umbriel workspaces option, created as needed"), I18n.tr("Fixed number", "Umbriel workspaces option, a set number that always exists"), I18n.tr("Named list", "Umbriel workspaces option, a list of workspace names")]

        enabled: !root.isDisabled
        settingKey: "displayUmbrielWorkspaces"
        text: I18n.tr("Workspaces")
        options: labels
        currentValue: labels[Math.max(0, values.indexOf(typeof setting === "number" ? "fixed" : named ? "named" : setting))]
        onValueChanged: value => {
            const choice = values[labels.indexOf(value)];
            DisplayConfigState.setUmbrielSetting(root.outputName, "workspaces", choice === "fixed" ? 10 : choice === "named" ? names : choice);
        }
    }

    SettingsTextFieldRow {
        id: nameEditor

        function add() {
            if (DisplayConfigState.addUmbrielWorkspaceName(root.outputName, value))
                value = "";
        }

        visible: workspacesRow.named
        enabled: !root.isDisabled
        leftIconName: "add"
        text: I18n.tr("Workspace name")
        onAccepted: add()

        actions: [
            DIconButton {
                variant: "filled"
                iconName: "add"
                Accessible.name: I18n.tr("Add")
                enabled: nameEditor.value.trim() !== ""
                onClicked: nameEditor.add()
            }
        ]
    }

    SettingsReorderList {
        id: nameList

        visible: workspacesRow.named
        enabled: !root.isDisabled
        model: workspacesRow.names
        onReordered: indices => DisplayConfigState.setUmbrielSetting(root.outputName, "workspaces", indices.map(i => workspacesRow.names[i]))

        delegate: SettingsReorderRow {
            id: nameRow

            required property string modelData

            reorderList: nameList
            title: modelData

            DActionButton {
                anchors.verticalCenter: parent.verticalCenter
                iconName: "delete"
                iconColor: Theme.error
                Accessible.name: I18n.tr("Remove")
                onClicked: DisplayConfigState.setUmbrielSetting(root.outputName, "workspaces", workspacesRow.names.filter(name => name !== nameRow.modelData))
            }
        }
    }

    SettingsEmptyRow {
        visible: workspacesRow.named && workspacesRow.names.length === 0
        text: I18n.tr("Add at least one name", "Umbriel named workspaces list, shown while it is empty")
    }

    SettingsSliderRow {
        visible: typeof workspacesRow.setting === "number"
        enabled: !root.isDisabled
        text: I18n.tr("Number of workspaces", "Umbriel display setting, slider label")
        minimum: 1
        maximum: 64
        unit: ""
        value: visible ? workspacesRow.setting : 10
        modified: false
        resetByKeys: false
        onSliderDragFinished: finalValue => DisplayConfigState.setUmbrielSetting(root.outputName, "workspaces", finalValue)
    }

    SettingsDropdownRow {
        readonly property var values: [null, "vertical", "horizontal"]
        readonly property var labels: [I18n.tr("Default"), I18n.tr("Vertical"), I18n.tr("Horizontal")]

        enabled: !root.isDisabled
        settingKey: "displayUmbrielWorkspaceAxis"
        text: I18n.tr("Workspace direction", "Umbriel display setting, whether workspaces are stacked or side by side")
        options: labels
        currentValue: labels[Math.max(0, values.indexOf(DisplayConfigState.getUmbrielSetting(root.outputName, "workspace_axis")))]
        onValueChanged: value => DisplayConfigState.setUmbrielSetting(root.outputName, "workspace_axis", values[labels.indexOf(value)])
    }
}
