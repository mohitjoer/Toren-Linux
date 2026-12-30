import QtQuick
import Quickshell.Io
import qs.Ui.Singletons

// One command at a time for a page that changes the system: `run` takes the
// command and, for a password, what to write to its standard input. `done` says
// how it went; `error` is what the command said, empty when the person closed
// the password prompt.
Item {
    id: task

    property string error: ""
    property string note: ""
    readonly property bool busy: proc.running
    property string tag: ""      // what is running, for the button that started it
    signal done(bool ok, string out, string tag)

    function run(command, input, tag) {
        if (proc.running) return;
        task.error = "";
        task.note = "";
        task.tag = tag || "";
        proc.input = input || "";
        proc.command = command;
        proc.stdinEnabled = true;
        proc.running = true;
    }

    Process {
        id: proc
        property string input: ""
        stdout: StdioCollector { id: out }
        stderr: StdioCollector { id: err }
        onStarted: {
            if (proc.input !== "") proc.write(proc.input);
            proc.input = "";
            proc.stdinEnabled = false;   // the end of the input
        }
        onExited: (code) => {
            // pkexec: 126 is a prompt the person closed, 127 one they failed
            if (code === 127) task.error = I18n.tr("That needs an administrator's password.");
            else if (code !== 0 && code !== 126) {
                var said = err.text.trim().split("\n").pop().replace(/^toren [a-z]+( [a-z]+)?: /, "");
                task.error = said !== "" ? said.charAt(0).toUpperCase() + said.slice(1) : I18n.tr("That did not work.");
            }
            // handed over with the result: a page may start the next step from here
            var was = task.tag;
            task.tag = "";
            task.done(code === 0, out.text.trim(), was);
        }
    }
}
