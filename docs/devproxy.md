# devproxy

Every tree's stack runs on the server on its own ports, and the browser runs on the laptop.
Forwarding each port by hand does not scale, and pointing the browser at the server's hostname breaks the moment a page calls an API on `127.0.0.1` or an OAuth provider redirects to `localhost`.

`devproxy` solves it with one SSH connection.
It opens a SOCKS proxy from the laptop to the server, and a dedicated browser profile sends everything through it, `localhost` included.
In that profile `localhost` is the server's, so every URL `keel stack up` prints works as printed.

`install.sh --global`'s step 1 links it into `~/.local/bin`; [switch.md](switch.md).

## Use

On the laptop:

```sh
devproxy browser            # start the proxy if it is not up, open the proxied profile
devproxy browser otherbox   # a different host
devproxy                    # just the proxy, in the foreground
```

The host defaults to `$DEVPROXY_HOST`, else `server`, and the port to `$DEVPROXY_PORT`, else `1080`.
The host is anything `ssh` accepts, so a Tailscale name or an alias from `~/.ssh/config` works.

The profile lives in `~/.config/devproxy-browser` and is separate from your normal browsing, which stays direct.

## Firefox

`devproxy browser` drives a Chromium-family browser.
For Firefox, make a separate profile (`firefox -P`), and in its `about:config` set:

```
network.proxy.type                      1
network.proxy.socks                     127.0.0.1
network.proxy.socks_port                1080
network.proxy.socks_version             5
network.proxy.socks_remote_dns          true
network.proxy.allow_hijacking_localhost true
```

The last one is the one that matters: without it Firefox never proxies `localhost`.

## Keeping it up

`devproxy browser` starts the proxy in the background when it is down.
For a proxy that survives sleep and network changes, run `devproxy` as a user service, for example with systemd:

```ini
# ~/.config/systemd/user/devproxy.service
[Service]
ExecStart=%h/.local/bin/devproxy
Restart=always
RestartSec=5

[Install]
WantedBy=default.target
```

```sh
systemctl --user enable --now devproxy
```
