import qs.modules.common.models.quickToggles
import QtQuick

AndroidQuickToggleButton {
    id: root

    toggleModel: DnsToggle {
        mainAction: () => root.openMenu()
    }
}
