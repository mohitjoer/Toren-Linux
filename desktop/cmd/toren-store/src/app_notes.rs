//! What the store says itself about shelf apps whose package carries only one
//! line and which have no Flathub entry to borrow from. Pictures are the
//! projects' own.

pub struct AppNote {
    pub pkg: &'static str,
    pub developer: &'static str,
    pub description: &'static str,
    pub screenshots: &'static [&'static str],
}

pub fn note_for(pkg: &str) -> Option<&'static AppNote> {
    APP_NOTES.iter().find(|note| note.pkg == pkg)
}

pub const APP_NOTES: &[AppNote] = &[
    AppNote {
        pkg: "git",
        developer: "The Git community",
        description: "Git keeps the full history of a project's files, so you can see what changed, go back to an earlier state, and work on several ideas at once in separate branches.\n\n\
            It is the version control system behind GitHub, GitLab and most software projects. Every copy holds the complete history and works without a network.\n\n\
            Git runs in the terminal: start with \"git clone ADDRESS\" to copy a project, or \"git init\" to begin a new one.",
        screenshots: &[],
    },
    AppNote {
        pkg: "lazygit",
        developer: "Jesse Duffield",
        description: "lazygit is a terminal interface for Git. Files, branches, commits and stashes sit side by side in panels, and common work takes a key press instead of a long command.\n\n\
            •  Stage whole files or single lines\n\
            •  Commit, push, pull and switch branches\n\
            •  Reorder, combine and edit earlier commits\n\
            •  Solve merge conflicts\n\n\
            Run \"lazygit\" inside a Git project. Press ? to see every key.",
        screenshots: &[
            "https://raw.githubusercontent.com/jesseduffield/lazygit/assets/demo/commit_and_push-compressed.gif",
            "https://raw.githubusercontent.com/jesseduffield/lazygit/assets/staging.gif",
        ],
    },
    AppNote {
        pkg: "tmux",
        developer: "Nicholas Marriott and contributors",
        description: "tmux runs several terminals inside one. Split the window into panes, keep more in separate windows, and move between them from the keyboard.\n\n\
            Its sessions keep running when you close the terminal or lose a remote connection, so you can come back later and find everything as you left it.\n\n\
            Run \"tmux\" to start, press Ctrl+B then D to leave a session running, and run \"tmux attach\" to return to it.",
        screenshots: &[],
    },
    AppNote {
        pkg: "btop",
        developer: "Jakob P. Liljenberg (aristocratos)",
        description: "btop shows what your computer is doing, live in the terminal: processor, memory, disks, network and every running process, drawn as graphs.\n\n\
            •  Sort, filter and search the process list\n\
            •  See details of one process, or stop it\n\
            •  Works with the mouse as well as the keyboard\n\
            •  Comes with many colour themes\n\n\
            Run \"btop\" to start and press Esc for the menu.",
        screenshots: &[
            "https://raw.githubusercontent.com/aristocratos/btop/main/Img/normal.png",
            "https://raw.githubusercontent.com/aristocratos/btop/main/Img/alt.png",
        ],
    },
    AppNote {
        pkg: "htop",
        developer: "The htop developers",
        description: "htop is an interactive list of everything running on your computer, with meters for processor and memory use on top.\n\n\
            Scroll through all processes, search and filter them, view them as a tree, change their priority, or stop one without typing its number.\n\n\
            Run \"htop\" to start. The keys are listed along the bottom, and the mouse works too.",
        screenshots: &["https://htop.dev/images/htop-2.0.png"],
    },
    AppNote {
        pkg: "ripgrep",
        developer: "Andrew Gallant (BurntSushi)",
        description: "ripgrep searches the text of a whole folder very quickly and shows each match with its file and line number.\n\n\
            It skips hidden and binary files, and whatever a project's .gitignore leaves out, so the results are the files you care about. Searches can use regular expressions and be limited to one type of file.\n\n\
            The command is \"rg\": for example, rg \"hello\" searches the current folder.",
        screenshots: &["https://burntsushi.net/stuff/ripgrep1.png"],
    },
    AppNote {
        pkg: "fzf",
        developer: "Junegunn Choi",
        description: "fzf is a search box for the terminal. Give it any list, such as files, command history or processes, and it narrows the list down as you type, even when you only type parts of the name.\n\n\
            It can show a preview beside the list, and it plugs into the shell, Vim and many other tools.\n\n\
            Run \"fzf\" in a folder to pick a file. With shell integration on, Ctrl+R searches your command history.",
        screenshots: &["https://raw.githubusercontent.com/junegunn/i/master/fzf-preview.png"],
    },
    AppNote {
        pkg: "fastfetch",
        developer: "The Fastfetch developers",
        description: "Fastfetch prints a short summary of your computer next to your system's logo: operating system, kernel, desktop, processor, graphics, memory, disks and more.\n\n\
            It is a fast replacement for neofetch. What it shows, in which order and with which logo can all be changed in a configuration file.\n\n\
            Run \"fastfetch\" to see it.",
        screenshots: &[
            "https://raw.githubusercontent.com/fastfetch-cli/fastfetch/dev/screenshots/example1.png",
            "https://raw.githubusercontent.com/fastfetch-cli/fastfetch/dev/screenshots/example4.png",
        ],
    },
    AppNote {
        pkg: "ghostty",
        developer: "Mitchell Hashimoto and contributors",
        description: "Ghostty is a fast terminal that draws with the graphics card and looks like a native part of the desktop.\n\n\
            •  Tabs and split panes\n\
            •  Hundreds of built-in colour themes, with separate ones for light and dark\n\
            •  Pictures inside the terminal, and font ligatures\n\
            •  Works well without any setup, with one plain text file for changes",
        screenshots: &[],
    },
    AppNote {
        pkg: "syncthing",
        developer: "The Syncthing Foundation",
        description: "Syncthing keeps folders the same on two or more of your devices. Files go directly from one device to the other, encrypted, and are never stored on somebody else's server.\n\n\
            You choose which folders to share and with which devices, and every device has to be approved first. It can also keep older versions of changed files.\n\n\
            It runs in the background and is set up in the browser, at http://127.0.0.1:8384.",
        screenshots: &["https://docs.syncthing.net/_images/gs1.png"],
    },
    AppNote {
        pkg: "qutebrowser",
        developer: "Florian Bruhn (The Compiler)",
        description: "qutebrowser is a web browser made for the keyboard, with keys like Vim's and very little on screen besides the page.\n\n\
            Press F to put a letter on every link and type it to follow the link, O to open an address, and : for commands. It includes ad blocking and can be configured in detail.",
        screenshots: &[
            "https://raw.githubusercontent.com/qutebrowser/qutebrowser/main/doc/img/main.png",
            "https://raw.githubusercontent.com/qutebrowser/qutebrowser/main/doc/img/downloads.png",
        ],
    },
    AppNote {
        pkg: "gparted",
        developer: "The GParted project",
        description: "GParted manages the partitions on your disks: create, delete, resize, move, copy, check and label them, on hard disks, SSDs and USB sticks.\n\n\
            Changes are collected first and only carried out when you press Apply. Back up important files before you do: a mistake or a power cut while partitions change can lose data.\n\n\
            It works with ext4, Btrfs, XFS, FAT32, NTFS and other file systems, given their tools are installed.",
        screenshots: &["https://gparted.org/screens/gparted-main-window.png"],
    },
];
