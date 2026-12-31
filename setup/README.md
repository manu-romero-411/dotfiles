# setup

System-level installers and tweaks. `$HOME` stays with chezmoi.

    ./setup/setup --dry-run      # show what would change
    ./setup/setup                # apply this host's lists and modules
    ./setup/setup sysctl         # apply only one module

Run it as your user; it calls `sudo` when needed. Debian only for now.
`LOG_LEVEL` can be `debug`, `info`, `warn` or `error`.

## Layout

- `hosts/NAME.conf`: lists, modules and values for one machine.
- `lists/NAME.apt`: one package per line, `#` for comments.
- `modules/NAME.sh`: one thing that needs more than `apt install`.
- `lib/`: logging and every operation that changes the system.

## Writing a module

Define `module_check` (succeeds when there is nothing to do) and
`module_apply`. Change the system only through the helpers in `lib/system.sh`,
so `--dry-run` keeps working. Values that differ between machines belong in the
host file, not in the module.
