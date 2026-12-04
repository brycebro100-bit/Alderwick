# Optional Omniscio companion bridge

`omniscio_bridge.gd` is an optional Godot Node, not an autoload. Add it to the scene tree before configuring it. It only sends read-only GET requests to the explicitly supplied loopback port. It never reads or saves credentials or session identity. The caller may provide a token in memory for capability search; disconnect clears it. Ping and status use their minimal unauthenticated contracts.

```gdscript
var bridge = preload("res://omniscio_bridge.gd").new()
add_child(bridge)
bridge.completed.connect(func(operation, state, data): print(operation, " ", state))
if bridge.configure(port, token):
    bridge.ping()
```

`ping()`, `status()` and `search_capabilities(query)` return false if a request cannot start. Only one request may run. Completion reports `ok`, `offline`, `unauthorized`, `forbidden`, `unavailable`, `http_error`, `invalid_response`, `too_large`, `timeout`, or `cancelled`; only `ok` includes parsed JSON data. Requests time out after five seconds, accept at most 256 KiB and never follow redirects. `disconnect_bridge()` cancels an active request and removes the in-memory configuration. No UI is installed by this module. Omniscio being offline must not block gameplay.
