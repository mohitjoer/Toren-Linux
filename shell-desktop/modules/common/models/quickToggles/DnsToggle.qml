import QtQuick
import qs.services
import qs.modules.common

// There is nothing to switch on or off: a click opens the choices, so the
// button that uses this sets mainAction.
QuickToggleModel {
    name: "DNS"
    statusText: Dns.label
    available: Dns.available
    toggled: !Dns.automatic
    icon: "dns"
    mainAction: () => {}
    hasMenu: true
    tooltipText: Dns.automatic
        ? Translation.tr("DNS: automatic")
        : Translation.tr("DNS: %1").arg(`${Dns.label} (${Dns.servers[0] ?? ""})`)
}
