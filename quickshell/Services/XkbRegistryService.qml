pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common

Singleton {
    id: root
    readonly property var log: Log.scoped("XkbRegistryService")

    readonly property bool available: DMSService.isConnected && DMSService.capabilities.includes("xkb")

    // About 135 KB of JSON, so it is held only while a page has a ref.
    property int refCount: 0
    property var registry: null
    property bool loading: false

    onRefCountChanged: sync()
    onAvailableChanged: sync()

    function sync() {
        if (refCount <= 0) {
            registry = null;
            return;
        }
        if (!available || registry || loading)
            return;
        loading = true;
        DMSService.sendRequest("xkb.registry", null, response => {
            root.loading = false;
            if (response.error) {
                root.log.warn("xkb.registry failed: " + response.error);
                return;
            }
            if (root.refCount > 0)
                root.registry = response.result;
        });
    }

    function describe(layouts, variants, callback) {
        if (!available) {
            callback(null);
            return;
        }
        DMSService.sendRequest("xkb.describe", {
            "layouts": layouts,
            "variants": variants
        }, response => {
            if (response.error)
                root.log.warn("xkb.describe failed: " + response.error);
            callback(response.result ?? null);
        });
    }
}
