# Static Roulette

Static Roulette is a 3D cassette duel against an entity that makes its moves on Sepolia. It is an entry for Zama Season
5 Confidential Gaming.

Play it at <https://rorical.github.io/static-roulette-fhe/> with a browser wallet on Sepolia.

## How to play

Connect a browser wallet on Sepolia, fund the session with 0.01 Sepolia ETH, and choose “Begin listening.” Both sides
start with five sanity. Each round reveals how many of its three to eight tapes are contaminated, then hides their
order. Use any eligible items on your turn before playing the next cassette.

The Loudspeaker targets the entity and always passes the turn. Monitoring headphones target you and let you keep the
turn if the tape is white noise. A contaminated tape costs its listener one sanity. The first side to reach zero loses.
When either side drops to two sanity or below, overload sets in for the rest of the game. Later rounds are at least half
contaminated and Earplugs stop working.

| Item           | Effect                                                                                                                             |
| -------------- | ---------------------------------------------------------------------------------------------------------------------------------- |
| Oscilloscope   | Privately reads the next tape.                                                                                                     |
| Listening log  | Privately reads up to two unread future tapes. Draws a replacement item if there are none.                                         |
| Degausser      | Ejects and reveals the next tape, then draws an item.                                                                              |
| Overwrite head | Makes the next tape contaminated and privately tells the user whether it changed.                                                  |
| Signal jammer  | Blocks the opponent's items until they pass a turn.                                                                                |
| Grappling hook | Destroys a random item on the opponent's desk. Hooks are exempt.                                                                   |
| Amp dial       | Doubles a contaminated Loudspeaker hit if the tape's kind was never changed. If the target survives, the shooter loses one sanity. |
| Earplugs       | Restores one sanity, up to five, before overload.                                                                                  |

## What stays confidential

With a public queue, a player could send every contaminated tape to the entity and use Monitoring headphones on every
white-noise tape to keep the turn. The inspection items would lose their purpose. Revealing whether an Overwrite head
changed the tape would also tell the opponent whether the Amp dial could double the next hit.

| State                                                                                                 | Onchain representation  | Who can read it and when                                                                                                                                                                                      |
| ----------------------------------------------------------------------------------------------------- | ----------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Player address, game status, winner, turn, sanity, round, head position, inventories and effect flags | Public                  | Anyone as the game progresses.                                                                                                                                                                                |
| Initial tape and contamination counts                                                                 | Public                  | Anyone when the round is dealt.                                                                                                                                                                               |
| Positions read by each side and positions where Overwrite head was used                               | Public masks            | Anyone when the corresponding action occurs.                                                                                                                                                                  |
| Kind of each tape                                                                                     | Encrypted `ebool`       | Oscilloscope and Listening log grant the player private reads. Overwrite head makes the new kind public knowledge. Play reveals the kind in its outcome. Ejection makes the tape handle publicly decryptable. |
| Whether Overwrite head actually changed the tape                                                      | Encrypted `ebool`       | The player can privately decrypt the result if they made the first overwrite on that position. An entity-first result stays contract-only. Repeating the item gives no new grant.                             |
| Entity's counts and comparisons                                                                       | Encrypted intermediates | The contract uses these in FHE. No user gets a decryption grant.                                                                                                                                              |
| Pending action type, handle and committed player target                                               | Public                  | Anyone once the action is committed.                                                                                                                                                                          |
| Pending decision, contamination and doubled-damage bits                                               | Encrypted `euint8`      | Anyone can publicly decrypt the committed outcome before settlement. Item outcomes have both tape bits cleared.                                                                                               |

When the entity knows the next tape, the contract uses its encrypted kind. Otherwise, it sums the contaminated tapes
among the remaining positions the entity has yet to read. It uses encrypted comparisons to tell whether the chance is at
least half or certain. These comparisons inform item priorities and the choice of where to play the tape. Only the
contract gets access to entity-only reads. Neither the deployer nor a transaction caller can decrypt those reads through
the game's permissions. The published move and announced counts can still support deductions.

## Randomness and verification

The hidden order is sampled without replacement using fully homomorphic encryption (FHE). For each slot before the last,
the contract reduces a 16-bit encrypted random draw modulo the number of remaining slots and compares it with the
encrypted number of contaminated tapes left. The result determines the tape kind and updates that count. The final slot
uses the remaining count directly. Every deal has exactly its announced composition. Exhaustive enumeration for all
legal round sizes and counts bounds the distance from uniform at `0.0000257945` in total variation. The bias comes from
moduli that do not divide the 16-bit sample space.

Public rolls hash block `prevrandao`, the game ID and a per-game nonce. They determine the starting side, round
composition, item draws, grapple targets and Listening log positions. An observer can recompute those rolls from chain
data. State-changing game calls must come directly from a wallet, which prevents a contract wrapper from inspecting a
roll and reverting it in the same transaction.

## Architecture

- `StaticRoulette.sol` handles game state, entry points and settlement.
- `StaticRouletteRules.sol` implements tape sampling, inventory, item effects and damage.
- `StaticRouletteEntity.sol` applies public item priorities first and computes the remaining choices in FHE. It stops
  after a new deal or eight immediate items so the client can resume in another transaction.

Godot renders the desk and plays animations from contract events. Its web export calls the TypeScript bridge, which uses
ethers for RPC and transactions and the Zama relayer SDK for decryption. The bridge reads confirmed state and gives a
pending action priority. It publicly decrypts the outcome, then submits the byte and proof to `resolve`. The contract
checks the KMS signatures against the current pending handle and consumes it once. When the entity has the turn and
there is no pending outcome, the bridge calls `advanceEntity`. Otherwise it waits for player input. The Godot editor can
run the local rules and bot.

The injected wallet funds a burner account. The burner signs turns and authorizes the player's private decryptions. Its
key stays in browser `localStorage` so the session can resume after a reload. The game origin and scripts on that origin
can access the key and act as the burner.

## Sepolia results

The deployed contract is `0x758731bA4Ce9836F077D0fc5d0D313183A79f717`. Its runtime is 14,586 bytes.
[Sepolia explorer](https://sepolia.etherscan.io/address/0x758731bA4Ce9836F077D0fc5d0D313183A79f717)

A scripted game finished in round two. Its 15 successful transactions used 11,815,720 gas total, ranging from 387,704 to
2,400,403 per transaction. Nine public decrypt calls took 3.125 to 4.024 seconds each, with a 3.623-second median. The
browser also completed full games in English and Simplified Chinese on Sepolia, including private item reads, automatic
entity turns and reload recovery. The browser funding test used an injected test wallet adapter.

| Hardhat mock transaction                                              | Total HCU | Depth HCU |
| --------------------------------------------------------------------- | --------: | --------: |
| Deal or redeal eight tapes                                            | 5,326,480 | 1,708,256 |
| Entity decision with eight unknown tapes                              | 1,144,416 |   921,032 |
| Resolve and publish the next entity decision with seven unknown tapes | 1,056,384 |   833,032 |

The measured transactions fit the respective limits of 20 million total and 5 million depth homomorphic complexity units
(HCU).

## Known limitations

- Read positions are public, including the Listening log's otherwise hidden selections. Counts, disclosed tape kinds and
  the entity's moves can narrow what remains unknown.
- Public rolls based on `prevrandao` are subject to block-selection bias. Which block includes an action can change its
  rolls.
- Burner recovery depends on `localStorage`. Clearing browser data removes local access to that burner.
- The browser presents transactions after one confirmation. A reorg can invalidate actions the desk has already shown.
- The entity's “true mix” shortcut comes from the original bot. It counts the actual kinds of unread tapes while its
  estimate and intermediate values remain encrypted.

## Tests and deployment

Use Node.js 22 and npm. From the repository root:

```sh
npm ci
npm run lint
npm test
```

The mock suite covers duel rules, entity choices, permissions, replay protection, HCU and a complete game. Run the Godot
rules tests with the same Godot version listed below.

```sh
godot --headless --path game --import
godot --headless --path game --script res://tests/run_tests.gd
```

To deploy and run the full-game Sepolia test, set the mnemonic for an account funded with Sepolia ETH and a Sepolia RPC
endpoint.

```sh
npx hardhat vars set MNEMONIC
npx hardhat vars set SEPOLIA_RPC_URL
npm run deploy:sepolia
npm run test:sepolia
```

Set `STATIC_ROULETTE_METRICS` to a writable file path to save the Sepolia transaction hashes, gas and decrypt timings.
Set `STATIC_ROULETTE_HCU` to a file path when running the mock suite to save the HCU measurements.

## Web game

Install Node.js 22, Godot 4.7.2, and the matching Web export templates. Make sure `godot` is on your PATH. From the
repository root, run the following commands.
[Godot 4.7.2 release](https://github.com/godotengine/godot/releases/tag/4.7.2-stable)

```sh
cd web
npm ci
cp .env.example .env
```

In `web/.env`, set `VITE_SEPOLIA_RPC_URL` to a browser-accessible Sepolia endpoint. Set these variables from the same
Sepolia deployment.

- `VITE_STATIC_ROULETTE_ADDRESS` for PvE
- `VITE_STATIC_ROULETTE_ARENA_ADDRESS` for PvP
- `VITE_STATIC_CHIPS_ADDRESS` for the CHIP token
- `VITE_STATIC_LEADERBOARD_ADDRESS` for the leaderboard
- `VITE_STATIC_ACHIEVEMENTS_ADDRESS` for the achievement collection

```sh
godot --headless --path ../game --import
npm run export:game
npm run build
npm run preview
```

The build output is in `web/dist/`.

To preview a project-path build locally, use the same base for build and preview.

```sh
npm run build -- --base=/static-roulette/
npm run preview -- --base=/static-roulette/
```

Open `http://localhost:4173/static-roulette/` in Chrome.

## Deploy to GitHub Pages

1. In the public repository, open **Settings → Pages** and select **GitHub Actions** as the source.
2. Under **Settings → Secrets and variables → Actions**, add the five contract addresses above as repository variables.
   Add the repository secret `VITE_SEPOLIA_RPC_URL` with the Sepolia RPC URL.
3. Push to `main` or run **Deploy web game to GitHub Pages** from the **Actions** tab. The workflow builds for the path
   reported by GitHub Pages and publishes `web/dist`. Open the deployment URL from the workflow run.

Vite embeds these values in the public browser bundle, including the RPC URL stored as a GitHub Actions secret. Use a
browser RPC key restricted to your Pages domain, such as `https://<owner>.github.io`.

## License

Static Roulette is released under the MIT license. Third-party notices cover the retained Hardhat template code and
bundled fonts. [MIT license](LICENSE) · [Hardhat template notice](THIRD_PARTY_NOTICES) ·
[Font licenses](game/fonts/fusion-pixel/)
