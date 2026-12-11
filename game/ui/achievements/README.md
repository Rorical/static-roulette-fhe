# Tape archive

Instantiate `res://ui/achievements/achievement_collection.tscn` under the room's full-rect instrument canvas, above the room viewport and before the VHS pass. Once it is in the tree, call `mount(room_viewport, placement, load_command, claim_command, contract_address, explorer_origin)` once. The preview places it on the right wall with `Transform3D(Basis(Vector3.UP, -PI / 2.0), Vector3(2.70, 0.82, -2.39))`. The prop faces local +Z.

- Supply the deployed `StaticAchievements` address. `explorer_origin` defaults to `https://sepolia.etherscan.io`. Owned items open `/nft/<contract_address>/<tokenId>`. An empty address leaves the token link hidden.
- Wire `load_command` to `window.staticRoulette.loadAchievements()`. Wire `claim_command` to `window.staticRoulette.claimAchievement(id, gameId?, mode?)`. The collection calls the function with only `id` for stats or with `id, gameId, mode` for a game achievement. Keep `gameId` as a decimal string across the Godot and JavaScript boundary.
- Feed decoded packets from the room's `window.staticRoulette.poll()` loop to `receive_bridge_message(message)`. A load returns `achievements` or an `error` with `command: "loadAchievements"`. A successful claim returns an updated snapshot followed by `idle` with `command: "claimAchievement"`. An `error` for that command releases the pending button for manual retry.
- Use `reset_wallet()` on account or chain changes to clear the archive and reload. The collection loads when opened. Call `reload_collection()` after mounting or reconnecting to refresh the rack while the player is seated.
- Use `open_collection()` and `close_collection()` if a room-level interaction needs to change the view. The archive also opens from its cabinet, and closes from the back button or Escape. `inspection_changed(is_open)` lets the room coordinate any competing controls or camera work. `inspect(id)` selects one cassette. Closing restores the previously active camera.

| Packet | Payload |
| --- | --- |
| `achievements` | `{ items: [{ id, key, title, rarity, kind, owned, claimable, tokenId, claimedAt, gameId, mode }] }` |
| `achievementUnlockable` | `{ id, gameId, mode }`. Lights the rack and signals that an achievement can be claimed. For stats achievements the game reference is context for the cue. |

Snapshot IDs and kinds are numbers, with kind `0` for stats and `1` for game. The bridge accepts a numeric or decimal-string achievement ID on claims. Once owned, an item carries a decimal-string `tokenId` and a Unix-second `claimedAt`. Otherwise both fields are null. Only claimable game achievements carry a decimal-string `gameId` and a mode of `pve` or `pvp` in the snapshot. The collection uses the local catalog for translated titles, conditions, and rarity labels.

## Preview

```sh
godot --headless --path game --import
godot --path game --rendering-method gl_compatibility --resolution 390x844 \
  res://ui/achievements/achievement_preview.tscn -- --locale=zh_CN --state=partial
```

Use `--locale=en` or `--locale=zh_CN` and `--state=zero`, `--state=partial`, or `--state=full`. The partial fixture opens on a post-game unlock with four tapes already owned. `--seated` starts at the desk. F8 emits a mock PvP finish qualifying for High Wire, and Claim completes on the mock after a short delay. The mock Etherscan link uses a fixture address. Use `--capture=/absolute/path.png` to save the viewport and exit.

## Rebuild the prop

```sh
blender -b --factory-startup --python-exit-code 1 --python game/props/achievements/build_archive.py
godot --headless --path game --import
```

The Blender builder uses the game's shape helpers and palette. Godot imports both GLBs with the room's surface-wear pass.
