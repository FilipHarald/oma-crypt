# oma-crypt

A small Omarchy bar widget that shows the unread count of the unified Inbox in
[crypt](https://github.com/anomalyco/crypt)'s Inbox mail app.

The badge uses the active theme's muted color at zero and its urgent color when
mail is unread, and shows `99+` above 99. It refreshes every 30 seconds.
Clicking it opens Inbox on Search for `is:unread` and refreshes the count. When Inbox's
background service isn't running, the widget dims and its tooltip says so.

The icon and badge are drawn a little larger than a stock bar icon, so the
count reads at a glance.

## How it works

Inbox runs a background service per profile (`inbox --serve`) with a loopback
HTTP API ([docs/api.md](https://github.com/anomalyco/crypt/blob/main/docs/api.md)).
`unread_count.py` reads the service's address and bearer secret from
`~/.local/share/ly.anoma.inbox/profile/service.json`, refuses anything that
isn't `http://127.0.0.1:<port>`, and sends `{"command":"Directory"}` to
`POST /api/command`. The answer comes from Inbox's local database: no mail
server is contacted. Only a bounded `{"count", "capped", "syncing"}` result
reaches the shell.

The count is Inbox's own, the one the app shows, so marking mail read updates
it at once. While an account's first sync is still downloading older mail, an
unread message the app hasn't downloaded yet isn't counted.

The plugin does not store anything, and it does not read credentials other
than the service's local bearer secret.

## Requirements

- Inbox installed at `~/.local/bin/inbox` (built from source, as a release
  build).
- `~/.local/bin/crypt-launch` for click-to-open: a script that focuses or
  starts Inbox and passes it the link `inbox://search?q=is%3Aunread` (its first
  argument). Without it, clicking only refreshes.
- Opening Search from a link needs an `inbox://search?q=…` link handler, which
  upstream Inbox doesn't have yet. Without it, Inbox just opens or comes forward.
- Optional: keep the service running without the window, so the count stays
  current after login:

  ```sh
  cp crypt-inbox.service ~/.config/systemd/user/
  systemctl --user enable --now crypt-inbox
  ```

## Install

```sh
omarchy plugin add https://github.com/FilipHarald/oma-crypt.git --enable
omarchy bar move filipharald.oma-crypt --section right
```

## Remove

```sh
omarchy plugin remove filipharald.oma-crypt
```

## Development

```sh
omarchy plugin validate .
/usr/bin/python3 -I -S unread_count.py
```

## License

MIT
