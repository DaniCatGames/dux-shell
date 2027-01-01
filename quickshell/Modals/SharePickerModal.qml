pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Markup
import qs.Services
import qs.Widgets
import "../Common/SharePickerModel.js" as SharePickerModel

DFloatingWindow {
    id: root
    readonly property var log: Log.scoped("SharePickerModal")

    property string socketPath: ""
    property var request: null
    property var selected: []
    property string kind: "monitor"
    readonly property var kinds: request?.kinds ?? []
    property string query: ""
    readonly property var sources: SharePickerModel.visibleSources(request, kind, query)
    readonly property int columns: 3
    readonly property bool choosingRegion: kind === "region"
    property bool keyboardNavigation: false

    objectName: "sharePickerModal"
    title: I18n.tr("Choose what to share", "screen share picker title")
    minimumSize: fittedMinimumSize(960, 740)
    maximumSize: minimumSize
    implicitWidth: minimumSize.width
    implicitHeight: minimumSize.height
    visible: false

    onClosed: cancel()

    function begin(path) {
        if (socketLoader.active)
            return false;
        socketPath = path;
        socketLoader.active = true;
        return true;
    }

    function present(line) {
        const parsed = SharePickerModel.parseRequest(line);
        if (!parsed) {
            log.warn("Unreadable share request");
            finish();
            return;
        }
        request = parsed;
        kind = parsed.kinds[0] ?? "monitor";
        selected = SharePickerModel.initialSelection(parsed);
        visible = true;
        focusSelection();
    }

    function focusSelection() {
        keyboardNavigation = false;
        grid.currentIndex = Math.max(0, sources.findIndex(source => selected.includes(source.key)));
        Qt.callLater(() => (choosingRegion ? regionButton : grid).forceActiveFocus());
    }

    function showKind(next) {
        searchField.text = "";
        query = "";
        kind = next;
        // A region is shared on its own.
        selected = choosingRegion ? [] : SharePickerModel.keepVisible(selected, sources, request.multiple);
        focusSelection();
    }

    function search(text) {
        if (!request)
            return;
        query = text;
        selected = SharePickerModel.keepVisible(selected, sources, request.multiple);
        grid.currentIndex = 0;
    }

    function pick(index) {
        const source = sources[index];
        if (!source)
            return;
        grid.currentIndex = index;
        selected = SharePickerModel.select(selected, source.key, request.multiple);
    }

    // Enter in the search only picks, so what gets shared is always seen selected first.
    function pickMatch() {
        if (sources.length === 0)
            return;
        if (!selected.includes(sources[0].key))
            pick(0);
        grid.forceActiveFocus();
    }

    function share() {
        if (selected.length > 0)
            reply(SharePickerModel.response(request, selected));
    }

    function selectRegion() {
        visible = false;
        regionLoader.active = true;
        regionLoader.item.start({
            regionOnly: true
        });
    }

    function cancel() {
        reply(SharePickerModel.response(null, []));
    }

    function reply(response) {
        const socket = socketLoader.item;
        if (socket?.connected) {
            socket.write(JSON.stringify(response) + "\n");
            socket.flush();
        }
        finish();
    }

    function finish() {
        socketLoader.active = false;
        visible = false;
        request = null;
        regionLoader.item?.dismiss();
        selected = [];
        query = "";
        searchField.text = "";
    }

    LazyLoader {
        id: regionLoader

        MarkupOverlay {
            onRegionPicked: (screenName, region) => root.reply(SharePickerModel.regionResponse(screenName, region))
            onDismissed: {
                regionLoader.active = false;
                if (!root.request)
                    return;
                root.visible = true;
                root.focusSelection();
            }
        }
    }

    Loader {
        id: socketLoader

        active: false
        onLoaded: item.connected = true

        sourceComponent: Socket {
            path: root.socketPath
            parser: SplitParser {
                onRead: line => root.present(line)
            }
            onConnectionStateChanged: {
                if (!connected)
                    Qt.callLater(root.finish);
            }
            onError: Qt.callLater(root.finish)
        }
    }

    DDialog {
        id: dialog

        anchors.fill: parent
        windowControls: windowControls
        title: root.title
        acceptEnabled: root.selected.length > 0
        onAccepted: root.share()
        onRejected: root.cancel()

        DButtonGroup {
            id: tabs

            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.kinds.length > 1
            checkEnabled: false
            model: root.kinds.map(kind => {
                switch (kind) {
                case "monitor":
                    return I18n.tr("Displays");
                case "window":
                    return I18n.tr("Windows");
                }
                return I18n.tr("Region", "screen share picker tab, a rectangle of the screen");
            })
            currentIndex: root.kinds.indexOf(root.kind)
            onSelectionChanged: (index, selected) => {
                if (selected)
                    root.showKind(root.kinds[index]);
            }
        }

        DSearchField {
            id: searchField

            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.round(parent.width * 2 / 3)
            visible: root.kind === "window"
            placeholderText: I18n.tr("Search windows", "screen share picker search placeholder")
            onTextEdited: root.search(text)
            onCleared: root.search("")
            Keys.onDownPressed: grid.forceActiveFocus()
            Keys.onReturnPressed: root.pickMatch()
            Keys.onEnterPressed: root.pickMatch()
        }

        DGridView {
            id: grid

            width: parent.width
            height: Math.max(0, dialog.availableContentHeight - y)
            clip: true
            activeFocusOnTab: true
            keyNavigationEnabled: false
            cellWidth: Math.floor(width / root.columns)
            cellHeight: Math.round(cellWidth * 9 / 16) + Theme.iconSizeLarge + Theme.spacingXL
            model: root.sources
            currentIndex: 0

            function step(move) {
                // With nothing marked yet, the first key press marks the first item instead of skipping it.
                const unmarked = !root.keyboardNavigation && root.selected.length === 0;
                root.keyboardNavigation = true;
                if (!unmarked)
                    move();
                revealIndex(currentIndex);
                if (!root.request.multiple)
                    root.pick(currentIndex);
            }

            Keys.onLeftPressed: step(moveCurrentIndexLeft)
            Keys.onRightPressed: step(moveCurrentIndexRight)
            Keys.onUpPressed: step(moveCurrentIndexUp)
            Keys.onDownPressed: step(moveCurrentIndexDown)
            Keys.onSpacePressed: {
                root.keyboardNavigation = true;
                root.pick(currentIndex);
            }
            Keys.onPressed: event => {
                if (!searchField.visible || !/^[^\s\x00-\x1f\x7f]$/u.test(event.text) || event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
                    return;
                searchField.text += event.text;
                searchField.forceActiveFocus();
                root.search(searchField.text);
                event.accepted = true;
            }

            delegate: Item {
                id: cell

                required property var modelData
                required property int index
                readonly property bool isMonitor: modelData.kind === "monitor"
                readonly property bool picked: root.selected.includes(modelData.key)

                width: grid.cellWidth
                height: grid.cellHeight

                StyledButton {
                    id: card

                    anchors.fill: parent
                    anchors.margins: Theme.spacingXS
                    focusPolicy: Qt.NoFocus
                    radius: Theme.cornerRadiusM
                    color: cell.picked ? Theme.secondaryContainer : Theme.floatingWindowNestedSurface
                    Accessible.role: root.request?.multiple ? Accessible.CheckBox : Accessible.RadioButton
                    Accessible.name: cell.modelData.title
                    Accessible.checked: cell.picked
                    onClicked: {
                        root.keyboardNavigation = false;
                        root.pick(cell.index);
                    }
                    onDoubleClicked: {
                        if (!root.request.multiple)
                            root.share();
                    }

                    Item {
                        id: previewArea

                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.bottom: label.top
                        anchors.margins: Theme.spacingS

                        ScreencopyView {
                            id: preview

                            anchors.centerIn: parent
                            constraintSize: Qt.size(previewArea.width, previewArea.height)
                            // A stopped view only captures again once its source is reassigned.
                            property bool stream: true
                            readonly property var source: cell.isMonitor ? Quickshell.screens.find(screen => screen.name === cell.modelData.output) ?? null : WindowCaptureService.captureSourceForIdentifier(cell.modelData.identifier)

                            live: true
                            captureSource: stream ? source : null
                            onStopped: {
                                stream = false;
                                streamRetry.restart();
                            }
                        }

                        Timer {
                            id: streamRetry
                            interval: Theme.tooltipDelay
                            onTriggered: preview.stream = true
                        }

                        DIcon {
                            anchors.centerIn: parent
                            visible: !preview.hasContent
                            name: cell.isMonitor ? "monitor" : "web_asset"
                            size: Theme.iconSizeLarge
                            color: Theme.onSurfaceVariant
                        }
                    }

                    Item {
                        id: label

                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: Theme.spacingM
                        height: Theme.iconSizeLarge

                        Row {
                            anchors.centerIn: parent
                            spacing: Theme.spacingS

                            Image {
                                id: appIcon

                                anchors.verticalCenter: parent.verticalCenter
                                visible: !cell.isMonitor && status === Image.Ready
                                width: Theme.iconSize
                                height: Theme.iconSize
                                sourceSize: Qt.size(width * Screen.devicePixelRatio, height * Screen.devicePixelRatio)
                                asynchronous: true
                                source: cell.isMonitor ? "" : Paths.getAppIcon(cell.modelData.appId, DesktopEntries.heuristicLookup(cell.modelData.appId))
                            }

                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.min(implicitWidth, label.width - (appIcon.visible ? appIcon.width + parent.spacing : 0))
                                text: cell.modelData.subtitle ? cell.modelData.title + " · " + cell.modelData.subtitle : cell.modelData.title
                                horizontalAlignment: appIcon.visible ? Text.AlignLeft : Text.AlignHCenter
                                wrapMode: Text.Wrap
                                elide: Text.ElideRight
                                maximumLineCount: 2
                                font.pixelSize: Theme.fontSizeSmall
                                font.weight: Theme.fontWeightMedium
                                color: cell.picked ? Theme.onSecondaryContainer : Theme.surfaceText
                            }
                        }
                    }

                    DIcon {
                        anchors.top: parent.top
                        anchors.right: parent.right
                        anchors.margins: Theme.spacingM
                        visible: cell.picked
                        name: "check_circle"
                        filled: true
                        size: Theme.iconSize
                        color: Theme.primary
                    }

                    StateLayer {
                        control: card
                        stateColor: cell.picked ? Theme.onSecondaryContainer : Theme.surfaceText
                    }

                    FocusRing {
                        anchors.margins: 0
                        radius: card.radius
                        visible: grid.activeFocus && root.keyboardNavigation && grid.currentIndex === cell.index
                    }
                }
            }

            Column {
                anchors.centerIn: parent
                visible: root.choosingRegion
                spacing: Theme.spacingM

                DIcon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    name: "crop_free"
                    size: Theme.iconSizeLarge * 2
                    color: Theme.primary
                }

                StyledText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: I18n.tr("Draw a rectangle on the screen to share only that part", "screen share picker, region tab")
                    color: Theme.onSurfaceVariant
                    font.pixelSize: Theme.fontSizeMedium
                }

                DButton {
                    id: regionButton

                    anchors.horizontalCenter: parent.horizontalCenter
                    text: I18n.tr("Select region", "screen share picker button, starts drawing a rectangle")
                    iconName: "crop_free"
                    onClicked: root.selectRegion()
                }
            }

            StyledText {
                anchors.centerIn: parent
                visible: grid.count === 0 && !root.choosingRegion
                text: root.query ? I18n.tr("No results") : root.kind === "window" ? I18n.tr("No windows to share", "screen share picker, empty window list") : I18n.tr("No displays to share", "screen share picker, empty display list")
                color: Theme.onSurfaceVariant
                font.pixelSize: Theme.fontSizeMedium
            }
        }

        actions: [
            DButton {
                text: I18n.tr("Deny", "verb, screen share picker button")
                iconName: "close"
                variant: "tonal"
                onClicked: root.cancel()
            },
            DButton {
                text: I18n.tr("Allow")
                iconName: "check"
                enabled: root.selected.length > 0
                onClicked: root.share()
            }
        ]
    }

    FloatingWindowControls {
        id: windowControls
        targetWindow: root
    }
}
