import QtQuick
import Quickshell
import qs.Common
import qs.Modals.FileBrowser
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets
import "../../Common/KeyboardLayouts.js" as KeyboardLayouts
import "../../Common/KeyboardOptions.js" as KeyboardOptions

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
        GreeterService.ensureDetected();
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

    // localed first: a cancelled prompt there skips the greeter sync and its sudo prompt.
    function applyToSystem() {
        const names = KeyboardLayoutService.systemNames;
        if (!names)
            return;
        LocaleService.setX11Keyboard(names, ok => {
            if (ok && GreeterService.configured)
                GreeterService.sync();
        });
    }

    function commit(key, value) {
        if (SettingsData[key] === value)
            return;
        SettingsData.set(key, value);
    }

    component OptionRow: SettingsDropdownRow {
        required property string group
        required property var labels
        readonly property string current: KeyboardOptions.valueFor(group, SettingsData.keyboardOptions)
        readonly property var values: KeyboardOptions.values(group)
        readonly property bool known: values.includes(current)

        options: known ? labels : labels.concat(current)
        optionValues: known ? values : values.concat(current)
        emptyText: labels[values.indexOf("")]
        currentValue: current
        onValueChanged: value => {
            const next = KeyboardOptions.withValue(group, SettingsData.keyboardOptions, value);
            if (next !== SettingsData.keyboardOptions)
                SettingsData.set("keyboardOptions", next);
        }
    }

    component KeymapNotice: SettingsNavRow {
        visible: KeyboardLayoutService.keymapActive
        iconName: "description"
        title: I18n.tr("A keymap file overrides these settings")
        hint: SettingsData.keyboardKeymapFile
        onClicked: SettingsSearchService.navigateToSection("keyboardKeymapFile")
    }

    LazyLoader {
        id: keymapBrowserLoader

        active: false

        FileBrowserModal {
            parentModal: root.parentModal
            browserTitle: I18n.tr("Select keymap file", "file browser title")
            bucket: "keymap"
            showHiddenFiles: true
            filters: ["*.xkb"]
            onAccepted: paths => root.commit("keyboardKeymapFile", paths[0])
            onDialogClosed: Qt.callLater(() => keymapBrowserLoader.active = false)
        }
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

        SettingsSetupBanner {
            visible: Fcitx5Service.configurable
            iconName: "language"
            text: I18n.tr("fcitx5 is running and sets the layout for each input method, so it overrides these layouts.", "keyboard settings banner when fcitx5 manages layouts")
            actionText: I18n.tr("Input Method Framework", "Name of settings tab for fcitx5 configuration")
            onActionClicked: root.parentModal?.navigateTo("fcitx5")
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
                    enabled: XkbRegistryService.registry !== null && !KeyboardLayoutService.keymapActive
                    onClicked: root.showPicker()
                }

                KeymapNotice {}

                // niri falls back to localed, the others to their own config, so name what is active instead.
                SettingsEmptyRow {
                    visible: root.layoutList.length === 0
                    enabled: !KeyboardLayoutService.keymapActive
                    text: KeyboardLayoutService.layoutKnown ? I18n.tr("No layouts set, using %1", "keyboard layouts empty state, %1 is the active layout name").arg(KeyboardLayoutService.currentLayout) : I18n.tr("No layouts set", "keyboard layouts empty state")
                }

                SettingsReorderList {
                    id: layoutReorder

                    visible: root.layoutList.length > 0
                    enabled: !KeyboardLayoutService.keymapActive
                    model: root.layoutList
                    onReordered: indices => root.saveLayouts(indices.map(i => root.layoutList[i]))

                    delegate: SettingsReorderRow {
                        id: layoutRow

                        required property var modelData
                        readonly property string description: KeyboardLayouts.describe(XkbRegistryService.registry, modelData)

                        reorderList: layoutReorder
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

                OptionRow {
                    visible: root.layoutList.length > 1
                    enabled: !KeyboardLayoutService.keymapActive
                    tags: ["keyboard", "layout", "switch", "shortcut", "xkb"]
                    settingKey: "keyboardSwitchShortcut"
                    text: I18n.tr("Switch layout shortcut")
                    group: "switchShortcut"
                    labels: [I18n.tr("Alt + Shift"), I18n.tr("Both Shift keys"), I18n.tr("Caps lock"), I18n.tr("Ctrl + Shift"), I18n.tr("None")]
                    description: current === "grp:alt_shift_toggle" ? I18n.tr("Alt + Shift shortcuts in apps and keybinds stop working.") : ""
                }

                SettingsTextFieldRow {
                    leftIconName: "edit"
                    placeholderText: I18n.tr("Type here to test", "keyboard layout test field placeholder")

                    actions: StyledText {
                        visible: KeyboardLayoutService.layoutKnown
                        text: KeyboardLayoutService.currentLayout
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.surfaceVariantText
                    }
                }
            }
        }

        SettingsDeferred {
            SettingsCard {
                width: parent.width
                tags: ["keyboard", "options", "caps", "compose", "super", "alt", "xkb"]
                title: I18n.tr("Special keys", "keyboard settings card for remapping Caps Lock, Compose, Alt and Super")
                settingKey: "keyboardKeysSettings"
                iconName: "keyboard_command_key"

                KeymapNotice {}

                OptionRow {
                    enabled: !KeyboardLayoutService.keymapActive
                    tags: ["keyboard", "caps", "lock", "escape", "ctrl", "remap"]
                    settingKey: "keyboardCapsLock"
                    text: I18n.tr("Caps lock key")
                    group: "capsLock"
                    labels: [I18n.tr("Caps lock"), I18n.tr("Ctrl", "key name"), I18n.tr("Swap with Ctrl", "caps lock key option"), I18n.tr("Escape", "key name"), I18n.tr("Swap with Escape", "caps lock key option"), I18n.tr("Backspace", "key name")]
                }

                OptionRow {
                    enabled: !KeyboardLayoutService.keymapActive
                    tags: ["keyboard", "compose", "accent", "special", "characters"]
                    settingKey: "keyboardCompose"
                    text: I18n.tr("Compose key")
                    description: I18n.tr("Press it, then a sequence like ' and e, to type é.")
                    group: "compose"
                    labels: [I18n.tr("Off"), I18n.tr("Right Alt", "key name"), I18n.tr("Right Ctrl", "key name"), I18n.tr("Menu", "key name"), I18n.tr("Caps lock")]
                }

                SettingsToggleRow {
                    enabled: !KeyboardLayoutService.keymapActive
                    tags: ["keyboard", "alt", "super", "swap", "mac"]
                    settingKey: "keyboardSwapAltSuper"
                    text: I18n.tr("Swap Alt and Super")
                    checked: KeyboardOptions.valueFor("altSuper", SettingsData.keyboardOptions) !== ""
                    onToggled: checked => root.commit("keyboardOptions", KeyboardOptions.withValue("altSuper", SettingsData.keyboardOptions, checked ? "altwin:swap_alt_win" : ""))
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

                SettingsRow {
                    id: systemRow

                    readonly property var names: KeyboardLayoutService.systemNames
                    readonly property var system: LocaleService.keyboard
                    readonly property bool applied: names !== null && system.layout === names.layout && (system.variant || "") === names.variant && (system.model || "") === names.model && (system.options || "") === names.options
                    readonly property bool working: LocaleService.busy || GreeterService.syncing
                    readonly property string systemLayouts: KeyboardLayouts.parse(system.layout, system.variant).map(e => KeyboardLayouts.describe(XkbRegistryService.registry, e) || KeyboardLayouts.code(e)).join(", ")

                    visible: LocaleService.available
                    tags: ["keyboard", "layout", "system", "greeter", "login", "console", "tty", "localed"]
                    settingKey: "keyboardApplySystem"
                    iconName: "computer"
                    title: I18n.tr("Apply to system", "keyboard settings row, pushes the layout to the login screen and console")
                    subtitle: I18n.tr("Use these settings on the login screen and in the console", "keyboard apply to system description")

                    DButton {
                        anchors.verticalCenter: parent.verticalCenter
                        text: I18n.tr("Apply")
                        busy: systemRow.working
                        enabled: LocaleService.loaded && systemRow.names !== null && !systemRow.applied && !systemRow.working
                        onClicked: root.applyToSystem()
                    }
                }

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

                    // Without the registry the model can only be typed.
                    SettingsTextFieldRow {
                        visible: !XkbRegistryService.available
                        resetKeys: ["keyboardModel"]
                        leftIconName: "keyboard"
                        text: I18n.tr("Model", "noun, hardware model of keyboard, display or printer")
                        value: SettingsData.keyboardModel
                        placeholderText: "pc104"
                        onEditingFinished: value => root.commit("keyboardModel", value)
                    }

                    SettingsDropdownRow {
                        readonly property var models: KeyboardOptions.models(XkbRegistryService.registry, SettingsData.keyboardModel)

                        visible: XkbRegistryService.available
                        settingKey: "keyboardModel"
                        text: I18n.tr("Model", "noun, hardware model of keyboard, display or printer")
                        enableFuzzySearch: true
                        options: [I18n.tr("Default")].concat(models.map(m => m.description))
                        optionValues: [""].concat(models.map(m => m.name))
                        emptyText: I18n.tr("Default")
                        currentValue: SettingsData.keyboardModel
                        onValueChanged: value => root.commit("keyboardModel", value)
                    }

                    SettingsTextFieldRow {
                        visible: CompositorService.isNiri || CompositorService.isHyprland
                        settingKey: "keyboardKeymapFile"
                        leftIconName: "description"
                        text: I18n.tr("Keymap file")
                        description: I18n.tr("Absolute or ~/ path to a .xkb keymap file. Overrides layouts/variants above.")
                        value: SettingsData.keyboardKeymapFile
                        placeholderText: "~/.config/keymap.xkb"
                        onEditingFinished: value => root.commit("keyboardKeymapFile", value)

                        actions: DButton {
                            text: I18n.tr("Browse")
                            onClicked: {
                                keymapBrowserLoader.active = true;
                                (keymapBrowserLoader.item as FileBrowserModal)?.open();
                            }
                        }
                    }
                }
            }
        }
    }
}
