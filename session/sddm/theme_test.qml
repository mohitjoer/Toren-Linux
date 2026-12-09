import QtQuick
import QtTest

// Runs the real theme against stand-ins for the objects SDDM injects, because
// the greeter itself cannot run without a display manager. Run by
// session/greeter_test.sh when qmltestrunner is installed.
Item {
    id: top
    width: 1600
    height: 900

    QtObject {
        id: sddm
        property bool canSuspend: true
        property bool canReboot: true
        property bool canPowerOff: true
        property var calls: []
        signal loginFailed()
        function login(user, pw, row) { calls.push(["login", user, pw, row]) }
        function powerOff() { calls.push(["powerOff"]) }
        function suspend() { calls.push(["suspend"]) }
        function reboot() { calls.push(["reboot"]) }
    }
    ListModel {
        id: userModel
        property string lastUser: "mohit"
        ListElement { name: "guest"; realName: ""; icon: "" }
        ListElement { name: "mohit"; realName: "Mohit"; icon: "" }
    }
    // Alphabetical, as SDDM lists them: Toren arrives last.
    ListModel {
        id: sessionModel
        ListElement { file: "/usr/share/wayland-sessions/gnome.desktop"; name: "GNOME" }
        ListElement { file: "/usr/share/wayland-sessions/hyprland.desktop"; name: "Hyprland" }
        ListElement { file: "/usr/share/wayland-sessions/toren.desktop"; name: "Toren" }
    }

    Loader {
        id: loader
        anchors.fill: parent
        focus: true
        source: Qt.resolvedUrl("themes/toren/Main.qml")
    }

    TestCase {
        name: "theme"
        when: windowShown

        // Each test gets a fresh theme: QML runs test functions alphabetically,
        // and a click in one must not leak into the next.
        function init() {
            sddm.calls = []
            loader.active = false
            loader.active = true
            tryVerify(function() { return loader.item.sessions.length === 3 })
            wait(100)
        }

        function chip(item, text) {
            if (item.text === text && item.clicked !== undefined)
                return item
            for (var i = 0; i < item.children.length; ++i) {
                var found = chip(item.children[i], text)
                if (found)
                    return found
            }
            return null
        }

        function named(item, objectName) {
            if (item.objectName === objectName)
                return item
            for (var i = 0; i < item.children.length; ++i) {
                var found = named(item.children[i], objectName)
                if (found)
                    return found
            }
            return null
        }

        function type(text) {
            for (var i = 0; i < text.length; ++i)
                keyClick(text[i])
        }

        function test_toren_is_listed_first_and_preselected() {
            compare(loader.item.sessions[0].name, "Toren")
            compare(loader.item.sessions[0].row, 2)
            compare(loader.item.sessionPos, 0)
            compare(loader.item.userName, "mohit")
        }

        function test_login_sends_user_password_and_the_models_row() {
            type("secret")
            keyClick(Qt.Key_Return)
            compare(sddm.calls.length, 1)
            compare(sddm.calls[0], ["login", "mohit", "secret", 2])
        }

        // Clearing the field after a failure used to wipe the message too.
        function test_failure_keeps_its_message_and_empties_the_field() {
            type("wrong")
            sddm.loginFailed()
            compare(loader.item.message, "Incorrect password")
            type("x")
            compare(loader.item.message, "")
            keyClick(Qt.Key_Return)
            compare(sddm.calls[0][2], "x")
        }

        function test_choosing_a_session_and_a_user_changes_the_login() {
            var button = named(loader.item, "settingsButton")
            var menu = named(loader.item, "settingsMenu")
            mouseClick(button)
            verify(menu.visible)
            verify(chip(loader.item, "Toren").active)
            mouseClick(chip(loader.item, "Hyprland"))
            verify(!menu.visible)
            compare(loader.item.sessions[loader.item.sessionPos].name, "Hyprland")
            mouseClick(button)
            verify(menu.visible)
            mouseClick(chip(loader.item, "guest"))
            verify(!menu.visible)
            compare(loader.item.userName, "guest")
            type("secret")
            keyClick(Qt.Key_Return)
            compare(sddm.calls.length, 1)
            compare(sddm.calls[0][1], "guest")
            compare(sddm.calls[0][3], 1)
        }

        function test_power_follows_what_the_daemon_allows() {
            mouseClick(chip(loader.item, "Shut down"))
            compare(sddm.calls[0], ["powerOff"])
            sddm.canReboot = false
            verify(!chip(loader.item, "Restart").visible)
            sddm.canReboot = true
        }

        function test_test_mode_sends_nothing() {
            loader.item.testMode = true
            keyClick(Qt.Key_Return)
            compare(sddm.calls.length, 0)
            loader.item.testMode = false
        }

        function test_clock_shows_time_and_date() {
            var timeText = named(loader.item, "clockTime")
            var dateText = named(loader.item, "clockDate")
            verify(timeText !== null)
            verify(dateText !== null)
            verify(timeText.text.length >= 4)
            verify(dateText.text.length >= 5)
        }

        function test_empty_face_shows_the_user_initial() {
            var mark = named(loader.item, "avatarMark")
            var fallback = named(loader.item, "avatarFallback")
            var label = named(loader.item, "userLabel")
            verify(mark !== null)
            verify(fallback !== null)
            verify(label !== null)
            verify(fallback.visible)
            compare(label.text, "Mohit")
            compare(mark.text, "M")
            mouseClick(named(loader.item, "settingsButton"))
            verify(named(loader.item, "settingsMenu").visible)
            mouseClick(chip(loader.item, "guest"))
            compare(loader.item.userName, "guest")
            compare(label.text, "guest")
            compare(mark.text, "G")
        }

        function test_password_pill_submits_from_its_button() {
            var pill = named(loader.item, "passwordPill")
            var hint = named(loader.item, "passwordHint")
            var submit = named(loader.item, "submitLogin")
            verify(pill !== null)
            verify(hint !== null)
            verify(submit !== null)
            compare(pill.radius, pill.height / 2)
            compare(hint.text, "Password")
            verify(hint.visible)
            type("secret")
            verify(!hint.visible)
            mouseClick(submit)
            compare(sddm.calls.length, 1)
            compare(sddm.calls[0], ["login", "mohit", "secret", 2])
        }

        function test_settings_menu_opens_on_the_gear_and_toren_is_active() {
            var button = named(loader.item, "settingsButton")
            var menu = named(loader.item, "settingsMenu")
            verify(button !== null)
            verify(menu !== null)
            verify(!menu.visible)
            var buttonAt = button.mapToItem(loader.item, 0, 0)
            verify(buttonAt.x > loader.item.width * 0.7)
            verify(buttonAt.y > loader.item.height * 0.7)
            mouseClick(button)
            verify(menu.visible)
            verify(chip(loader.item, "Toren").active)
            verify(chip(loader.item, "Mohit").active)
            verify(userModel.count > 0)
            mouseClick(button)
            verify(!menu.visible)
        }

        function test_escape_and_scrim_close_the_settings_menu() {
            var button = named(loader.item, "settingsButton")
            var menu = named(loader.item, "settingsMenu")
            mouseClick(button)
            verify(menu.visible)
            keyClick(Qt.Key_Escape)
            verify(!menu.visible)
            verify(loader.status === Loader.Ready)
            mouseClick(button)
            verify(menu.visible)
            mouseClick(named(loader.item, "settingsScrim"), 80, 450)
            verify(!menu.visible)
        }

        function test_battery_charge_shows_percent_and_hides_when_unknown() {
            var pill = named(loader.item, "batteryPill")
            var percent = named(loader.item, "batteryPercent")
            var glyph = named(loader.item, "batteryGlyph")
            var shutdown = chip(loader.item, "Shut down")
            verify(pill !== null)
            verify(percent !== null)
            verify(glyph !== null)
            verify(shutdown !== null)
            var powerAt = shutdown.mapToItem(loader.item, 0, 0)
            verify(powerAt.x > loader.item.width * 0.45)
            verify(powerAt.y < loader.item.height * 0.25)
            loader.item.chargePercent = 80
            loader.item.chargeStatus = "Charging"
            verify(pill.visible)
            compare(percent.text, "80%")
            verify(glyph.showBolt)
            loader.item.chargeStatus = "Not charging"
            verify(!glyph.showBolt)
            loader.item.chargePercent = -1
            verify(!pill.visible)
        }
    }
}
