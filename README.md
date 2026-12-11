# Static Roulette

Static Roulette is a 3D cassette duel on Sepolia. Play against an onchain entity or take the other seat against a human
in the Arena. Each round tells you how many tapes are contaminated. Their order stays encrypted, so deciding who hears
the next tape takes a read, a guess, or an item.

[Play on Sepolia](https://rorical.github.io/static-roulette-fhe/) ·
[Zama Developer Program Season 5: Confidential Gaming](https://www.zama.org/post/zama-developer-program-mainnet-season-5-confidential-gaming)

> This project is not audited, endorsed or operated by Zama. Use at your own risk.

## How to play

Start with the offline tutorial in the lobby. Its practice duel and field manual cover the desk, all eight items, and
who can see each tape reading. The tutorial runs without a wallet or ETH.

For an onchain duel, connect a browser wallet on Sepolia and fund the session key with 0.01 Sepolia ETH for gas. Choose
the entity, a public Arena queue, or an Arena invite. Approve the selected game contract as a CHIP operator, including
for free play. The faucet gives each wallet 1,000 CHIP once every 24 hours.

Both sides start with five sanity. A round deals three to eight tapes and announces the initial contaminated count. Use
eligible items before playing the next cassette. The Loudspeaker targets your opponent and passes the turn. Monitoring
headphones target you and let you keep the turn on white noise. A contaminated tape costs its listener one sanity. The
first side to reach zero loses. Once either side drops to two sanity or below, overload lasts for the rest of the game.
New rounds are at least half contaminated and Earplugs stop working.

| Item           | Effect                                                                                                                             |
| -------------- | ---------------------------------------------------------------------------------------------------------------------------------- |
| Oscilloscope   | Privately reads the next tape.                                                                                                     |
| Listening log  | Privately reads up to two unread future tapes. Draws a replacement item if there are none.                                         |
| Degausser      | Ejects and reveals the next tape, then draws an item.                                                                              |
| Overwrite head | Makes the next tape contaminated. On first use at that position, the acting session can privately read whether it changed.         |
| Signal jammer  | Blocks the opponent's items until they pass a turn.                                                                                |
| Grappling hook | Destroys a random eligible item on the opponent's desk. Hooks are exempt.                                                          |
| Amp dial       | Doubles a contaminated Loudspeaker hit if the tape's kind was never changed. If the target survives, the shooter loses one sanity. |
| Earplugs       | Restores one sanity, up to five, before overload.                                                                                  |

## What stays confidential

Tape order and CHIP amounts are private by default. Knowing the queue would let a player send every contaminated tape to
the opponent and keep the turn on every white-noise tape. FHEVM lets the rules use tape kinds without publishing the
queue, and lets the inspection items grant access to just the tapes they read.

| State                                                                                                            | Who can read it and when                                                                                                                                                                                                                                                                                    |
| ---------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Main wallet and session addresses, game status, turn, sanity, round, head position, inventories and effect flags | Public during play. The initial composition and the positions read or overwritten are also public.                                                                                                                                                                                                          |
| Tape kinds                                                                                                       | Encrypted as `ebool`. Oscilloscope and Listening log grant the acting human session access to the selected kinds. The entity's reads stay within its contract. Overwrite head makes the new kind known to both sides.                                                                                       |
| Whether an overwrite changed the tape                                                                            | An encrypted bit records the first overwrite. Only the acting session gets a private human read. An entity-first result stays contract-only, and repeating the item gives no new grant.                                                                                                                     |
| Committed actions                                                                                                | The pending kind, acting seat, applicable item or player target, and ciphertext handles are public. The seed and any decision byte are publicly decryptable after the commitment. A play byte carries the target, contamination and doubled-damage bits. An entity byte can combine an item and a playback. |
| Ejected tapes                                                                                                    | Degausser makes the ejected tape's kind publicly decryptable when the item resolves.                                                                                                                                                                                                                        |
| CHIP balances, actual deposits and payouts                                                                       | Encrypted as `euint64`. The main wallet can authorize private decryption of its balance, its own deposit and any payout it receives. An authorized transfer participant can opt to disclose that transfer amount through CHIP.                                                                              |
| Arena entry                                                                                                      | The stake tier is public. At match start the contract publicly decrypts a single bit saying whether both deposits matched that tier. A successful check makes the deposits and pot inferable.                                                                                                               |

Public decryption follows each commitment. On a finishing play, the last action's seed and play outcome are publicly
decrypted through the same path as earlier plays. The winner and final game state are public. An Arena timeout can
publish a winner and settle the encrypted pot without a final tape reveal. At game end, the remaining queue, private
readings, and CHIP amounts keep their existing decryption permissions. Counts, disclosed tape kinds, overwrite use, and
the entity's published moves can still narrow what remains unknown.

## Stakes, the Arena and records

### CHIP and the house

Static Chips is a six-decimal ERC-7984 token using OpenZeppelin Confidential Contracts. The main wallet owns the balance
and approves each game contract separately. The browser's approval lasts 30 days when first set or renewed after expiry.
The browser encrypts the PvE stake before submitting it. The contract caps it at 1,000 CHIP and at the house's encrypted
unreserved capital. The amount actually transferred is the stake. A wallet that cannot cover the capped amount transfers
zero. The house reserves twice the actual stake in encrypted accounting. A win pays that amount, including the player's
original stake. The house keeps the stake on a loss or when the player replaces a live duel.

### The entity

The PvE contract uses the encrypted kind when the entity knows the next tape. Otherwise it counts the actual
contaminated tapes among the remaining positions it has yet to read. The bot uses encrypted comparisons for whether
contamination is at least half or certain. The comparisons and counts stay in the contract's FHE computation. Only the
selected move and its applicable outcome bits are published through settlement.

### The Arena

The public queue pairs players at 0, 10, 100 or 1,000 CHIP, with one waiting slot per tier. An invite opens an unlisted
game at the same tiers. Each main wallet can have one waiting or active Arena game. The host can cancel before a guest
joins and reclaim the actual deposit. When a guest joins, the contract compares both encrypted deposits with the tier
and reveals their combined validity. A failed check refunds the actual transfers. A win pays both encrypted deposits to
the winner, with no rake.

The Arena gives the active seat 180 seconds to commit its next action, measured by block timestamps. A valid item or a
white-noise headphones play can give the same seat a fresh deadline when it can act again. The clock is disabled while a
decryption is pending. At the deadline or later, moves are rejected and anyone can submit a timeout claim to award the
game to the other seat.

### Leaderboard

Only the two configured game contracts write results. Games, wins, losses, wins by mode, current and best streaks, and
Arena Elo are public per main wallet. Elo starts at 1,200 with a K-factor of 32. The room's terminal ranks PvE by wins
against the entity and Arena by rating. CHIP amounts stay in encrypted escrow and token records.

### Achievements

The tape archive has 11 claimable soulbound ERC-721 achievements. A claim from the main wallet checks public leaderboard
stats or a finished game from one of the two configured game contracts. For example, By a Thread checks a win with one
sanity left and High Wire checks an Arena win at the 1,000 CHIP tier. Each wallet can claim each achievement once. A
finished game can be used once per achievement across both seats, so only one seat can use a given match for First
Listen. Tokens are permanently locked under ERC-5192. The contract generates their JSON and cassette SVG onchain in
`tokenURI`. Tutorial progress stays local.

## Randomness and verification

A start, a play, or an item that needs randomness commits the action onchain and generates a fresh encrypted
`FHE.randEuint64()` seed. The entity's encrypted decisions also use a pending commitment. Once the commit transaction is
included, anyone can request public decryption of the stored handles. `resolve` verifies the KMS signatures against the
current ordered handles, consumes the commitment once, and emits `SeedRevealed`.

Public draws use `keccak256(abi.encode(seed, gameId, counter++)) % upperBound`, with the counter starting at zero for
each settlement. This covers the starting seat, round composition, item draws, grapple targets, and Listening log
positions. The room's roll readout links to the settlement transaction. Observers can replay the public draws from its
seed and the game state.

The hidden order uses separate encrypted 16-bit draws. Each draw is reduced modulo the number of remaining slots and
compared with the encrypted remaining contaminated count. The final slot uses that count directly. Each deal has exactly
the announced composition, with a small modulo bias in the order. Replaying the published seed verifies the public draws
while the separate tape samples stay encrypted.

A pending commitment fixes the whole conditional settlement chain it triggers. Its seed becomes public before `resolve`,
so anyone can foresee the public outcome, including follow-up entity item rolls and the public draws of a
same-transaction deal. The verified outcome and the current game state fix those rolls. No one can change the chain
between reveal and settlement. A PvE player can abandon first, which records a loss and forfeits the stake.

Fairness relies on Zama's coprocessor RNG, threshold KMS decryption, and the canonical chain. Anyone with a valid proof
and gas can settle. Block producers can order, delay, or censor transactions. A reorg can remove a commitment. A relayer
or KMS outage can leave Arena slots and deposits locked because the timeout path is disabled during pending settlement.
[Zama's encrypted randomness guide](https://docs.zama.org/protocol/solidity-guides/smart-contract/operations/random)

## Known limits

- Arena stats are per wallet. One person with two wallets can farm wins, streaks and Elo through timeouts, including in
  private games. High Wire can also be earned this way if both wallets fund the 1,000 CHIP tier.
- Regular counts all leaderboard games, including PvE games replaced before the first deal resolves. Replacing a live
  PvE duel records a loss. Leaving a duel open leaves its result unrecorded.
- Private invites are first-come. The game ID is visible onchain, and any eligible wallet can take the guest seat.
- When the house cap binds, a funded player's accepted PvE stake can reveal the house's unreserved capital. If other
  changes are known, that can expose information about earlier deposits.
- The browser stores the burner key in `localStorage` for reload recovery. Scripts on the game origin can use the key,
  and clearing browser data removes local access to it. Arena seats have no session-key rotation.
- The tape archive looks for game-based claims in the latest game for each mode and in eligible game IDs saved by that
  browser. Older games can still be used by calling the collection with the game contract and ID.
- The desk uses one confirmation. A reorg can invalidate an action already shown in the room.

## Architecture

- [contracts/](contracts/) contains the Solidity game and economy. `StaticRouletteGame` handles action commitments and
  settlement, `StaticRouletteRules` handles the tapes, items and damage, and `StaticRouletteEntity` handles the PvE bot.
  `StaticRoulette` and `StaticRouletteArena` share those game rules and the CHIP escrow code.
- [web/](web/) contains the TypeScript bridge. It uses ethers for RPC and signing and the Zama relayer SDK for input
  encryption and decryption. The main wallet signs entries, CHIP approvals and achievement claims. The burner signs
  turns and authorizes private tape reads. The bridge prioritizes pending actions, submits public decryption proofs, and
  advances the entity when it has the turn and no action is pending.
- [game/](game/) contains the Godot room, desk, animations and offline practice rules. The Web export uses the bridge to
  render confirmed chain state and events. The Godot editor can run the local rules and bot.

## Sepolia contracts

| Contract              | Sepolia address                                                                                                                 |
| --------------------- | ------------------------------------------------------------------------------------------------------------------------------- |
| Static Chips (CHIP)   | [`0x598AB99A7f27C90d1A775990aeA9bdB731dd3301`](https://sepolia.etherscan.io/address/0x598AB99A7f27C90d1A775990aeA9bdB731dd3301) |
| Static Leaderboard    | [`0xB6661125DA20632598D4d8B50C1800E307d111dB`](https://sepolia.etherscan.io/address/0xB6661125DA20632598D4d8B50C1800E307d111dB) |
| Static Roulette (PvE) | [`0xB021e0E068975E12A0527DE066a9336D81066176`](https://sepolia.etherscan.io/address/0xB021e0E068975E12A0527DE066a9336D81066176) |
| Static Roulette Arena | [`0x73E7ecfFDb5Da9a0d80E539067aba65b3cB8A8a6`](https://sepolia.etherscan.io/address/0x73E7ecfFDb5Da9a0d80E539067aba65b3cB8A8a6) |
| Static Achievements   | [`0x01326A2BC96D9d29B20E95dAba1e0dB4bC8eBE18`](https://sepolia.etherscan.io/address/0x01326A2BC96D9d29B20E95dAba1e0dB4bC8eBE18) |

## Tests and contract deployment

Use Node.js 22 and npm. From the repository root, run the contract checks.

```sh
npm ci
npm run lint
npm run compile
npm test
```

The Hardhat mock suite covers game rules, entity choices, decryption permissions, replay protection, escrow, Arena
timeouts, leaderboard updates, achievement claims, and homomorphic complexity (HCU). Set `STATIC_ROULETTE_HCU` to a
writable file path to save the HCU samples.

Use Godot 4.7.2 for the game tests. Put `godot` on your PATH.
[Godot release](https://github.com/godotengine/godot/releases/tag/4.7.2-stable)

```sh
godot --headless --path game --import
godot --headless --path game --script res://tests/run_tests.gd
```

For a fresh Sepolia deployment, set the Hardhat variables with a funded Sepolia account and an RPC endpoint.

```sh
npx hardhat vars set MNEMONIC
npx hardhat vars set SEPOLIA_RPC_URL
npm run deploy:sepolia
npm run test:sepolia
```

The deploy scripts create CHIP and the leaderboard, deploy both games, lock the leaderboard writers, fund the PvE house
with 10 million CHIP, and deploy the achievement collection against those contracts. The Sepolia test submits real
transactions to play through a PvE duel. Set `STATIC_ROULETTE_METRICS` to a writable file path to record the transaction
hashes, gas and decryption timings.

## Web game

Install the matching Godot Web export templates. From the repository root, prepare the web project.

```sh
cd web
npm ci
cp .env.example .env
```

Set these values in `web/.env`. Use contract addresses from the same deployment.

| Variable                             | Value                                   | GitHub Actions setting |
| ------------------------------------ | --------------------------------------- | ---------------------- |
| `VITE_STATIC_ROULETTE_ADDRESS`       | PvE address                             | Repository variable    |
| `VITE_STATIC_ROULETTE_ARENA_ADDRESS` | Arena address                           | Repository variable    |
| `VITE_STATIC_CHIPS_ADDRESS`          | CHIP address                            | Repository variable    |
| `VITE_STATIC_LEADERBOARD_ADDRESS`    | Leaderboard address                     | Repository variable    |
| `VITE_STATIC_ACHIEVEMENTS_ADDRESS`   | Achievement collection address          | Repository variable    |
| `VITE_SEPOLIA_RPC_URL`               | Browser-accessible Sepolia RPC endpoint | Repository secret      |

Vite embeds these values in the public browser bundle. Use a browser RPC key scoped to the deployed site if your RPC
provider supports origin restrictions.

From `web/`, test the bridge, export the game and preview the build.

```sh
npm test
npm run export:game
npm run build
npm run preview
```

Run the Godot import step above before exporting. The build output is in `web/dist/`. Open the URL printed by Vite.

## Deploy to GitHub Pages

1. In the repository's Pages settings, select **GitHub Actions** as the source.
2. In **Settings → Secrets and variables → Actions**, add the five address variables and the RPC secret listed above.
3. Push to `main` or run **Deploy web game to GitHub Pages** from the Actions tab. The workflow uses the base path
   reported by Pages and publishes `web/dist/`.

## License

Static Roulette is released under the [MIT license](LICENSE). Third-party licenses cover the retained Zama FHEVM Hardhat
template code and the bundled fonts. [Third-party notices](THIRD_PARTY_NOTICES) ·
[Font licenses](game/fonts/fusion-pixel/)
