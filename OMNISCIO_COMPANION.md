# Optional Omniscio health bridge

`omniscio_bridge.gd` is an optional Godot Node. Add it to the scene tree and connect `status_changed(snapshot)` before use. Call `configure(true, port)` and then `refresh()`. `stop()` cancels pending work and disables the bridge. Disabled bridges send no requests.

The bridge reads only the unauthenticated loopback `/status` endpoint, with a two-second timeout, 64 KiB response limit, no redirects and at most one request in flight. It accepts no credentials and reports only `state`, `app_version`, and `route_schema`. States are `disconnected`, `connecting`, `ready`, `unavailable`, `unauthorized`, `forbidden`, `unsupported`, `timeout`, and `invalid`. An offline or unready companion does not block gameplay. No autoload or screen is installed by this module.
