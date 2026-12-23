import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick

QuickToggleButton {
    visible: Dns.available
    toggled: !Dns.automatic
    buttonIcon: "dns"
    StyledToolTip {
        text: Translation.tr("DNS: %1").arg(Dns.label)
    }
}
