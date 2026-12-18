import QtQuick
import Quickshell
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets
import "../../Common/KeyboardLayouts.js" as KeyboardLayouts

Item {
    id: root

    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true

    property var parentModal: null

    readonly property var layoutList: KeyboardLayouts.parse(SettingsData.keyboardLayouts, SettingsData.keyboardVariants)

    Component.onCompleted: {
        XkbRegistryService.refCount++;
        LocaleService.refCount++;
        KeyboardLayoutService.consumers++;
    }
    Component.onDestruction: {
        XkbRegistryService.refCount--;
        LocaleService.refCount--;
        KeyboardLayoutService.consumers--;
    }

    function pickerItems() {
        const system = LocaleService.keyboard;
        const locale = LocaleService.loaded ? LocaleService.locale : LocaleService.sessionLocale;
        const entries = KeyboardLayouts.pickerEntries(XkbRegistryService.registry, layoutList, KeyboardLayouts.parse(system.layout, system.variant), KeyboardLayouts.territories(locale));
        const suggested = I18n.tr("Suggested");
        const all = I18n.tr("All layouts", "keyboard layout picker section");
        return entries.map(e => ({
                    "id": KeyboardLayouts.code(e),
                    "text": e.description,
                    "description": KeyboardLayouts.code(e),
                    "icon": "keyboard",
                    "category": e.suggested ? suggested : all,
                    "layout": e.layout,
                    "variant": e.variant
                }));
    }

    function showPicker() {
        pickerLoader.active = true;
        if (!pickerLoader.item)
            return;
        pickerLoader.item.widgets = pickerItems();
        pickerLoader.item.show();
    }

    function saveLayouts(list) {
        const value = KeyboardLayouts.serialize(list);
        commit("keyboardLayouts", value.layouts);
        commit("keyboardVariants", value.variants);
    }

    function commit(key, value) {
        if (SettingsData[key] === value)
            return;
        SettingsData.set(key, value);
    }

    LazyLoader {
        id: pickerLoader

        active: false

        WidgetPickerWindow {
            id: picker

            objectName: "keyboardLayoutPicker"
            parentModal: root.parentModal
            title: I18n.tr("Add layout", "title for keyboard layout picker window")
            searchPlaceholder: I18n.tr("Search")
            onWidgetChosen: widget => {
                root.saveLayouts(root.layoutList.concat({
                    "layout": widget.layout,
                    "variant": widget.variant
                }));
                picker.hide();
            }
            onVisibleChanged: {
                if (!visible)
                    widgets = [];
            }
        }
    }

    ConfigInclude {
        id: inputInclude
        includeKind: "input"
        procTag: "input-include-keyboard"
        onFixed: SettingsData.updateCompositorInput()
    }

    SettingsPage {
        id: settingsColumn

        IncludeSetupBanner {
            include: inputInclude
            visibleCondition: CompositorService.supportsInputConfig
        }

        SettingsDeferred {
            SettingsCard {
                width: parent.width
                tags: ["keyboard", "layout", "language", "input", "xkb"]
                title: I18n.tr("Layouts")
                settingKey: "keyboardLayoutsSettings"
                iconName: "keyboard"

                headerActions: DButton {
                    text: I18n.tr("Add")
                    iconName: "add"
                    buttonHeight: Theme.buttonHeightXS
                    enabled: XkbRegistryService.registry !== null
                    onClicked: root.showPicker()
                }

                // niri falls back to localed, the others to their own config, so name what is active instead.
                SettingsEmptyRow {
                    visible: root.layoutList.length === 0
                    text: KeyboardLayoutService.layoutKnown ? I18n.tr("No layouts set, using %1", "keyboard layouts empty state, %1 is the active layout name").arg(KeyboardLayoutService.currentLayout) : I18n.tr("No layouts set", "keyboard layouts empty state")
                }

                SettingsReorderList {
                    id: layoutReorder

                    visible: root.layoutList.length > 0
                    model: root.layoutList
                    onReordered: indices => root.saveLayouts(indices.map(i => root.layoutList[i]))

                    delegate: SettingsReorderRow {
                        id: layoutRow

                        required property var modelData
                        readonly property string description: KeyboardLayouts.describe(XkbRegistryService.registry, modelData)

                        reorderList: layoutReorder
                        reorderEnabled: root.layoutList.length > 1
                        title: description || KeyboardLayouts.code(modelData)
                        subtitle: {
                            const code = description ? KeyboardLayouts.code(modelData) : "";
                            if (index !== 0 || root.layoutList.length < 2)
                                return code;
                            return code ? I18n.tr("Default") + ", " + code : I18n.tr("Default");
                        }

                        DActionButton {
                            anchors.verticalCenter: parent.verticalCenter
                            iconName: "close"
                            iconColor: Theme.error
                            tooltipText: I18n.tr("Remove")
                            onClicked: root.saveLayouts(KeyboardLayouts.remove(root.layoutList, layoutRow.index))
                        }
                    }
                }

                SettingsDropdownRow {
                    tags: ["keyboard", "layout", "switch", "shortcut", "xkb"]
                    settingKey: "keyboardOptions"
                    resetKeys: []
                    text: I18n.tr("Switch layout shortcut")
                    options: [I18n.tr("Alt + Shift"), I18n.tr("Both Shift keys"), I18n.tr("Caps lock"), I18n.tr("Custom / None")]
                    description: currentValue === options[0] ? I18n.tr("Alt + Shift shortcuts in apps and keybinds stop working.") : ""
                    currentValue: {
                        const opt = SettingsData.keyboardOptions;
                        if (opt.includes("grp:alt_shift_toggle"))
                            return options[0];
                        if (opt.includes("grp:shifts_toggle"))
                            return options[1];
                        if (opt.includes("grp:caps_toggle"))
                            return options[2];
                        return options[3];
                    }
                    onValueChanged: value => {
                        const idx = options.indexOf(value);
                        let opt = SettingsData.keyboardOptions.split(",").filter(o => !o.startsWith("grp:")).join(",");

                        let newGrp = "";
                        switch (idx) {
                        case 0:
                            newGrp = "grp:alt_shift_toggle";
                            break;
                        case 1:
                            newGrp = "grp:shifts_toggle";
                            break;
                        case 2:
                            newGrp = "grp:caps_toggle";
                            break;
                        }

                        if (newGrp)
                            opt = opt ? opt + "," + newGrp : newGrp;
                        SettingsData.set("keyboardOptions", opt);
                    }
                }
            }
        }

        SettingsDeferred {
            SettingsCard {
                width: parent.width
                tags: ["keyboard", "repeat", "delay", "rate", "numlock", "behavior"]
                title: I18n.tr("Behavior")
                settingKey: "keyboardBehaviorSettings"
                iconName: "settings"

                SettingsButtonGroupRow {
                    visible: CompositorService.isNiri
                    tags: ["keyboard", "track", "layout"]
                    settingKey: "keyboardTrackLayout"
                    text: I18n.tr("Remember layout")
                    model: [I18n.tr("Globally", "adverb, remember keyboard layout option, opposite of per window"), I18n.tr("Per window")]
                    currentIndex: SettingsData.keyboardTrackLayout === "window" ? 1 : 0
                    onSelectionChanged: (index, selected) => {
                        if (!selected)
                            return;
                        SettingsData.set("keyboardTrackLayout", index === 1 ? "window" : "global");
                    }
                }

                SettingsToggleRow {
                    tags: ["keyboard", "numlock", "startup"]
                    settingKey: "keyboardNumlock"
                    text: I18n.tr("Num Lock at startup")
                    checked: SettingsData.keyboardNumlock
                    onToggled: checked => SettingsData.set("keyboardNumlock", checked)
                }

                SettingsSliderRow {
                    tags: ["keyboard", "repeat", "delay", "speed"]
                    settingKey: "keyboardRepeatDelay"
                    text: I18n.tr("Repeat delay")
                    value: SettingsData.keyboardRepeatDelay || 600
                    minimum: 100
                    maximum: 2000
                    step: 50
                    unit: "ms"
                    onSliderValueChanged: newValue => SettingsData.set("keyboardRepeatDelay", newValue)
                }

                SettingsSliderRow {
                    tags: ["keyboard", "repeat", "rate", "speed"]
                    settingKey: "keyboardRepeatRate"
                    text: I18n.tr("Repeat rate")
                    value: SettingsData.keyboardRepeatRate || 25
                    minimum: 1
                    maximum: 100
                    step: 1
                    unit: "/s"
                    onSliderValueChanged: newValue => SettingsData.set("keyboardRepeatRate", newValue)
                }
            }
        }

        SettingsAdvancedSection {
            SettingsDeferred {
                SettingsCard {
                    width: parent.width
                    tags: ["keyboard", "layout", "variant", "model", "xkb", "advanced", "keymap"]
                    title: I18n.tr("Advanced")
                    settingKey: "keyboardAdvanced"
                    iconName: "tune"

                    SettingsTextFieldRow {
                        resetKeys: ["keyboardLayouts"]
                        leftIconName: "keyboard"
                        text: I18n.tr("Layouts", "noun plural, keyboard layouts card title and field label")
                        value: SettingsData.keyboardLayouts
                        placeholderText: "us,de"
                        onEditingFinished: value => root.commit("keyboardLayouts", value)
                    }

                    SettingsTextFieldRow {
                        resetKeys: ["keyboardVariants"]
                        leftIconName: "keyboard"
                        text: I18n.tr("Variant", "noun, xkb keyboard layout variant field label")
                        value: SettingsData.keyboardVariants
                        placeholderText: "colemak"
                        onEditingFinished: value => root.commit("keyboardVariants", value)
                    }

                    SettingsTextFieldRow {
                        resetKeys: ["keyboardOptions"]
                        leftIconName: "tune"
                        text: I18n.tr("XKB options")
                        description: I18n.tr("Advanced comma-separated libxkbcommon options.")
                        value: SettingsData.keyboardOptions
                        placeholderText: "compose:ralt,ctrl:nocaps"
                        onEditingFinished: value => root.commit("keyboardOptions", value)
                    }

                    SettingsTextFieldRow {
                        resetKeys: ["keyboardModel"]
                        leftIconName: "keyboard"
                        text: I18n.tr("Model", "noun, hardware model of keyboard, display or printer")
                        value: SettingsData.keyboardModel
                        placeholderText: "pc104"
                        onEditingFinished: value => root.commit("keyboardModel", value)
                    }

                    SettingsTextFieldRow {
                        visible: CompositorService.isNiri || CompositorService.isHyprland
                        resetKeys: ["keyboardKeymapFile"]
                        leftIconName: "description"
                        text: I18n.tr("Keymap file")
                        description: I18n.tr("Absolute or ~/ path to a .xkb keymap file. Overrides layouts/variants above.")
                        value: SettingsData.keyboardKeymapFile
                        placeholderText: "~/.config/keymap.xkb"
                        onEditingFinished: value => root.commit("keyboardKeymapFile", value)
                    }
                }
            }
        }
    }
}
