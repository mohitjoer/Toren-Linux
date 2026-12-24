# toren-prowl (project search with secrets masked)

`toren-prowl` is installed at `/usr/bin/toren-prowl`. It searches and reads the project
for coding agents and masks secrets in what it returns. Nothing runs in the background:
there is no index, database, server or port, and the MCP server lives only while a
coding tool uses it. The `toren-prowl` skill has the commands and rules.

At every login `toren-session` runs `toren-prowl wire --installed`, alongside
`toren-agent wire --installed`: the Toren skills and prowl's MCP search are
registered in the coding tools that are actually installed. Run `wire` by hand
only when the user asks, or when a tool was installed during the session.

```sh
toren-prowl search --root . <query>         # cited path:line search
toren-prowl read --root . <path> 10 60      # a masked line range
toren-prowl files --root . --glob '*.go'    # the project's files
toren-prowl wire --installed                # register in coding tools (login does this)
toren-prowl status                          # which installed tools have prowl
```
