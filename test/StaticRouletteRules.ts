import { expect } from "chai";
import { deployments, ethers, fhevm } from "hardhat";

import { approveGame, confirmed, decryptPending, Item, Pending, playFullGame, startPve } from "./duel-client";
import { configure, deployHarness, expandSeed, expectDenied, play, resolve, setFixtureRolls } from "./duel-fixture";

describe("StaticRoulette rules", function () {
  before(function () {
    if (!fhevm.isMock) this.skip();
  });

  for (const toSpeaker of [false, true]) {
    for (const contaminated of [false, true]) {
      it(`plays ${contaminated ? "contamination" : "white noise"} on ${toSpeaker ? "speaker" : "headphones"}`, async function () {
        const { roulette } = await deployHarness();
        const id = await configure(roulette, [contaminated, true]);
        await play(roulette, id, toSpeaker);
        const game = await roulette.getGame(id);
        expect(game.head).to.equal(1n);
        expect(game.activeSide).to.equal(toSpeaker || contaminated ? 1n : 0n);
        expect(game.sanity).to.deep.equal([!toSpeaker && contaminated ? 4n : 5n, toSpeaker && contaminated ? 4n : 5n]);
      });
    }
  }

  it("privately reveals only the positions selected by scope and monitor", async function () {
    const { roulette, player, outsider } = await deployHarness();
    const tapes = [true, false, true, false];
    const id = await configure(roulette, tapes, { items: [[Item.Oscilloscope, Item.Monitor, Item.Oscilloscope], []] });
    const address = await roulette.getAddress();
    const { contaminated } = await roulette.tapeHandles(id);
    await expectDenied(fhevm.userDecryptEbool(contaminated[0], address, player));

    await expect(roulette.useItem(id, Item.Oscilloscope)).to.emit(roulette, "TapesLearned").withArgs(id, 0, 1);
    expect((await roulette.getGame(id)).items[0]).to.deep.equal([1n, 0n]);
    expect(await fhevm.userDecryptEbool(contaminated[0], address, player)).to.equal(true);

    await confirmed(roulette.useItem(id, Item.Monitor));
    const pending = await roulette.getGame(id);
    expect(pending.pending).to.equal(Pending.Item);
    expect(pending.items[0]).to.deep.equal([1n, 0n]);
    expect(pending.knownMask[0]).to.equal(1n);
    await resolve(roulette, id);
    const game = await roulette.getGame(id);
    expect(game.knownMask[1]).to.equal(0n);
    expect([7n, 11n, 13n]).to.include(game.knownMask[0]);
    for (let position = 0; position < tapes.length; ++position) {
      if (game.knownMask[0] & (1n << BigInt(position))) {
        expect(await fhevm.userDecryptEbool(contaminated[position], address, player)).to.equal(tapes[position]);
      } else {
        await expectDenied(fhevm.userDecryptEbool(contaminated[position], address, player));
      }
      await expectDenied(fhevm.userDecryptEbool(contaminated[position], address, outsider));
      await expectDenied(fhevm.publicDecryptEbool(contaminated[position]));
    }
    await confirmed(roulette.useItem(id, Item.Oscilloscope));
    expect((await roulette.getGame(id)).knownMask).to.deep.equal(game.knownMask);
  });

  it("grants fixture-only private access to tapes configured as player-known", async function () {
    const { roulette, player, outsider } = await deployHarness();
    const id = await configure(roulette, [true, false], { knownMask: [1, 2] });
    const address = await roulette.getAddress();
    const { contaminated } = await roulette.tapeHandles(id);
    expect(await fhevm.userDecryptEbool(contaminated[0], address, player)).to.equal(true);
    await expectDenied(fhevm.userDecryptEbool(contaminated[0], address, outsider));
    await expectDenied(fhevm.userDecryptEbool(contaminated[1], address, player));
  });

  it("replaces a monitor when there are no unread future tapes", async function () {
    const { roulette } = await deployHarness();
    const id = await configure(roulette, [true, false], { items: [[Item.Monitor, Item.Monitor], []] });
    await confirmed(roulette.useItem(id, Item.Monitor));
    await expect(resolve(roulette, id)).to.emit(roulette, "TapesLearned").withArgs(id, 0, 2);
    await confirmed(roulette.useItem(id, Item.Monitor));
    await expect(resolve(roulette, id)).to.emit(roulette, "ItemDrawn");
    const game = await roulette.getGame(id);
    expect(game.knownMask).to.deep.equal([2n, 0n]);
    expect(game.items[0]).to.have.length(1);
  });

  it("reveals the ejected tape publicly, draws a replacement and restarts an empty round", async function () {
    const { roulette } = await deployHarness();
    const id = await configure(roulette, [true], { items: [[Item.Degausser], []] });
    const handle = (await roulette.tapeHandles(id)).contaminated[0];
    await confirmed(roulette.useItem(id, Item.Degausser));
    await expect(resolve(roulette, id)).to.emit(roulette, "TapeEjected").withArgs(id, 0, handle);
    expect(await fhevm.publicDecryptEbool(handle)).to.equal(true);
    const game = await roulette.getGame(id);
    expect(game.roundNumber).to.equal(2n);
    expect(game.activeSide).to.equal(0n);
    expect(game.pending).to.equal(0n);
    expect(game.head).to.equal(0n);
    expect(game.items[0].length - game.items[1].length).to.equal(1);
    for (const current of (await roulette.tapeHandles(id)).contaminated) {
      await expectDenied(fhevm.publicDecryptEbool(current));
    }
  });

  for (const initiallyContaminated of [false, true]) {
    it(`keeps the overwrite history for an initially ${initiallyContaminated ? "contaminated" : "clean"} tape`, async function () {
      const { roulette, player, outsider } = await deployHarness();
      const id = await configure(roulette, [initiallyContaminated, true], {
        items: [[Item.Overwrite, Item.Overwrite, Item.Amp], []],
      });
      await confirmed(roulette.useItem(id, Item.Overwrite));
      const overwritten = (await roulette.tapeHandles(id)).overwritten[0];
      const game = await roulette.getGame(id);
      expect(game.knownMask).to.deep.equal([1n, 1n]);
      expect(game.overwriteUsed).to.equal(1n);
      expect(await fhevm.userDecryptEbool(overwritten, await roulette.getAddress(), player)).to.equal(
        !initiallyContaminated,
      );
      await expectDenied(fhevm.userDecryptEbool(overwritten, await roulette.getAddress(), outsider));
      await expectDenied(fhevm.publicDecryptEbool(overwritten));

      await confirmed(roulette.useItem(id, Item.Overwrite));
      expect((await roulette.tapeHandles(id)).overwritten[0]).to.equal(overwritten);
      await confirmed(roulette.useItem(id, Item.Amp));
      await play(roulette, id, true);
      expect((await roulette.getGame(id)).sanity).to.deep.equal(initiallyContaminated ? [4n, 3n] : [5n, 4n]);
    });
  }

  it("keeps amp through white-noise headphones, refuses stacking, then doubles a speaker play", async function () {
    const { roulette } = await deployHarness();
    const id = await configure(roulette, [false, true, false], { items: [[Item.Amp, Item.Amp], []] });
    await confirmed(roulette.useItem(id, Item.Amp));
    await expect(roulette.useItem(id, Item.Amp)).to.be.revertedWithCustomError(roulette, "ItemUnavailable");
    await play(roulette, id, false);
    expect((await roulette.getGame(id)).amplified).to.equal(true);
    await play(roulette, id, true);
    const game = await roulette.getGame(id);
    expect(game.sanity).to.deep.equal([4n, 3n]);
    expect(game.amplified).to.equal(false);
  });

  for (const isLethal of [true, false]) {
    it(
      isLethal ? "skips backlash on a lethal amp play" : "ends the game when amp backlash is lethal",
      async function () {
        const { roulette } = await deployHarness();
        const id = await configure(roulette, [true], { amplified: true, sanity: isLethal ? [5, 2] : [1, 5] });
        await play(roulette, id, true);
        const game = await roulette.getGame(id);
        expect(game.status).to.equal(2n);
        expect(game.winner).to.equal(isLethal ? 0n : 1n);
        expect(game.sanity).to.deep.equal(isLethal ? [5n, 0n] : [0n, 3n]);
        expect(game.roundNumber).to.equal(1n);
        expect(game.overloaded).to.equal(true);
        await expect(roulette.play(id, true)).to.be.revertedWithCustomError(roulette, "GameNotPlaying");
      },
    );
  }

  it("preserves jam through white-noise headphones and clears it when the jammed side passes", async function () {
    const { roulette } = await deployHarness();
    const id = await configure(roulette, [false, false, true, true], {
      items: [[Item.Jammer, Item.Jammer], [Item.Oscilloscope]],
      knownMask: [0, 2],
    });
    await confirmed(roulette.useItem(id, Item.Jammer));
    await expect(roulette.useItem(id, Item.Jammer)).to.be.revertedWithCustomError(roulette, "ItemUnavailable");
    await play(roulette, id, true);
    expect(await decryptPending(roulette, id)).to.have.property("value", 36n);
    await resolve(roulette, id);
    const kept = await roulette.getGame(id);
    expect(kept.jammed[1]).to.equal(true);
    expect(kept.items[1]).to.deep.equal([0n]);
    await resolve(roulette, id);
    const passed = await roulette.getGame(id);
    expect(passed.activeSide).to.equal(0n);
    expect(passed.jammed[1]).to.equal(false);
  });

  it("grapples non-hooks, preserving the order of the remaining inventory", async function () {
    const { roulette } = await deployHarness();
    const id = await configure(roulette, [true, false], {
      items: [
        [Item.Grapple, Item.Grapple],
        [Item.Grapple, Item.Earplugs, Item.Grapple],
      ],
    });
    await confirmed(roulette.useItem(id, Item.Grapple));
    await expect(resolve(roulette, id)).to.emit(roulette, "ItemDestroyed").withArgs(id, 1, Item.Earplugs);
    expect((await roulette.getGame(id)).items[1]).to.deep.equal([5n, 5n]);
    await expect(roulette.useItem(id, Item.Grapple)).to.be.revertedWithCustomError(roulette, "ItemUnavailable");
  });

  it("grappling a later duplicate erases the first matching copy", async function () {
    const { roulette } = await deployHarness();
    const id = await configure(roulette, [true, false], {
      items: [[Item.Grapple], [Item.Amp, Item.Grapple, Item.Jammer, Item.Amp]],
    });
    await setFixtureRolls(roulette, id, [3], ([target]) => target === 2);
    await confirmed(roulette.useItem(id, Item.Grapple));
    await expect(resolve(roulette, id)).to.emit(roulette, "ItemDestroyed").withArgs(id, 1, Item.Amp);
    expect((await roulette.getGame(id)).items[1]).to.deep.equal([5n, 4n, 6n]);
  });

  it("heals once with earplugs at four sanity and refuses them when full or overloaded", async function () {
    const { roulette } = await deployHarness();
    const items: [[number, number], []] = [[Item.Earplugs, Item.Earplugs], []];
    const id = await configure(roulette, [true], { items, sanity: [4, 5] });
    await expect(roulette.useItem(id, Item.Earplugs)).to.emit(roulette, "SanityChanged").withArgs(id, 0, 5);
    await expect(roulette.useItem(id, Item.Earplugs)).to.be.revertedWithCustomError(roulette, "ItemUnavailable");

    const overloaded = await configure(roulette, [true], { items, sanity: [2, 5], overloaded: true });
    await expect(roulette.useItem(overloaded, Item.Earplugs)).to.be.revertedWithCustomError(
      roulette,
      "ItemUnavailable",
    );
  });

  it("starts overload at two sanity and redeals with at least half contaminated, without drawing earplugs", async function () {
    const { roulette } = await deployHarness();
    const id = await configure(roulette, [true], { sanity: [5, 3] });
    const receipt = await play(roulette, id, true);
    const game = await roulette.getGame(id);
    expect(game.overloaded).to.equal(true);
    expect(game.roundNumber).to.equal(2n);
    expect(game.contaminatedCount * 2n >= game.tapeCount).to.equal(true);
    expect(game.contaminatedCount < game.tapeCount).to.equal(true);
    const events = receipt.logs.map((log) => roulette.interface.parseLog(log));
    const afterDeal = events.slice(events.findIndex((event) => event?.name === "RoundStarted") + 1);
    const firstItemUse = afterDeal.findIndex((event) => event?.name === "ItemUsed");
    const dealEvents = firstItemUse < 0 ? afterDeal : afterDeal.slice(0, firstItemUse);
    const roundDraws = dealEvents.flatMap((event) => (event?.name === "ItemDrawn" ? [event.args] : []));
    const playerDraws = roundDraws.filter((draw) => draw.side === 0n);
    expect(playerDraws.length).to.be.oneOf([2, 3]);
    expect(roundDraws).to.have.length(playerDraws.length * 2);
    expect(roundDraws.map((draw) => draw.item)).not.to.include(BigInt(Item.Earplugs));
    expect(game.activeSide).to.equal(1n);
    expect(game.pending).to.be.oneOf([Pending.Item, Pending.Entity]);
  });

  it("redeals on the same turn after white-noise headphones with a full inventory", async function () {
    const { roulette } = await deployHarness();
    const full = [0, 1, 2, 3, 4, 5];
    const id = await configure(roulette, [false], {
      items: [full, full],
      knownMask: [1, 1],
      jammed: [true, false],
      amplified: true,
    });
    await play(roulette, id, false);
    const game = await roulette.getGame(id);
    expect(game.roundNumber).to.equal(2n);
    expect(game.activeSide).to.equal(0n);
    expect(game.jammed[0]).to.equal(true);
    expect(game.amplified).to.equal(true);
    expect(game.knownMask).to.deep.equal([0n, 0n]);
    expect(game.overwriteUsed).to.equal(0n);
    expect(game.items).to.deep.equal([full.map(BigInt), full.map(BigInt)]);
  });

  it("binds proofs to the pending handle and value, consumes them once, and abandons superseded games", async function () {
    const { roulette, player, outsider } = await deployHarness();
    const id = await configure(roulette, [false, true, true]);
    await expect(roulette.connect(outsider).play(id, true)).to.be.revertedWithCustomError(roulette, "WrongTurn");
    await confirmed(roulette.play(id, false));
    const first = await decryptPending(roulette, id);
    await expect(
      roulette.resolve(
        id,
        ethers.AbiCoder.defaultAbiCoder().encode(["uint8", "uint64"], [37, first.seed]),
        first.proof,
      ),
    ).to.be.reverted;
    await expect(roulette.play(id, false)).to.be.revertedWithCustomError(roulette, "OutcomeAlreadyPending");
    await confirmed(roulette.connect(outsider).resolve(id, first.cleartexts, first.proof));
    await expect(roulette.resolve(id, first.cleartexts, first.proof)).to.be.revertedWithCustomError(
      roulette,
      "NoOutcomePending",
    );

    await confirmed(roulette.play(id, true));
    const second = await decryptPending(roulette, id);
    await expect(roulette.resolve(id, second.cleartexts, first.proof)).to.be.reverted;
    await approveGame(await roulette.chips(), await roulette.getAddress(), player);
    await confirmed(startPve(roulette, player, player.address, 0n, id));
    expect(await roulette.currentGameOf(player.address)).to.be.greaterThan(id);
    expect((await roulette.getGame(id)).status).to.equal(3n);
    await expect(roulette.resolve(id, second.cleartexts, second.proof)).to.be.revertedWithCustomError(
      roulette,
      "GameNotPlaying",
    );
  });

  it("rejects replay of a proof when the next commitment has identical cleartexts", async function () {
    const { roulette } = await deployHarness();
    const id = await configure(roulette, [false, false, true]);

    await confirmed(roulette.setNextSeed(42));
    await confirmed(roulette.play(id, false));
    const firstHandle = (await roulette.getGame(id)).pendingHandle;
    const first = await decryptPending(roulette, id);
    expect(first.value).to.equal(36n);
    await confirmed(roulette.resolve(id, first.cleartexts, first.proof));

    await confirmed(roulette.setNextSeed(42));
    await confirmed(roulette.play(id, false));
    const secondHandle = (await roulette.getGame(id)).pendingHandle;
    expect(secondHandle).not.to.equal(firstHandle);
    const second = await decryptPending(roulette, id);
    expect(second.cleartexts).to.equal(first.cleartexts);
    await expect(roulette.resolve(id, second.cleartexts, first.proof)).to.be.reverted;
    expect((await roulette.getGame(id)).head).to.equal(1n);
    await confirmed(roulette.resolve(id, second.cleartexts, second.proof));
    expect((await roulette.getGame(id)).head).to.equal(2n);
  });

  it("locks each public draw until verification and expands the first deal deterministically", async function () {
    const { roulette, player, outsider } = await deployHarness();
    await approveGame(await roulette.chips(), await roulette.getAddress(), player);
    await setFixtureRolls(roulette, 1n, [2], ([firstSide]) => firstSide === 0);
    await confirmed(startPve(roulette, player, outsider.address));
    const id = await roulette.currentGameOf(player.address);
    const committed = await roulette.getGame(id);
    expect(committed.pending).to.equal(Pending.Start);
    expect(committed.roundNumber).to.equal(0n);
    expect(committed.tapeCount).to.equal(0n);
    expect(committed.items).to.deep.equal([[], []]);
    await expect(roulette.connect(outsider).play(id, true)).to.be.revertedWithCustomError(
      roulette,
      "OutcomeAlreadyPending",
    );

    const reveal = await decryptPending(roulette, id);
    const forged = ethers.AbiCoder.defaultAbiCoder().encode(["uint64"], [reveal.seed ^ 1n]);
    await expect(roulette.resolve(id, forged, reveal.proof)).to.be.reverted;
    expect(await roulette.getGame(id)).to.deep.equal(committed);
    await expect(roulette.connect(outsider).resolve(id, reveal.cleartexts, reveal.proof))
      .to.emit(roulette, "SeedRevealed")
      .withArgs(id, Pending.Start, reveal.seed);

    const [firstSide, countOffset] = expandSeed(reveal.seed, id, [2, 6]);
    const count = 3 + countOffset;
    const [, , contaminatedOffset, ...items] = expandSeed(reveal.seed, id, [2, 6, count - 1, 8, 8, 8, 8]);
    const dealt = await roulette.getGame(id);
    expect(dealt.activeSide).to.equal(BigInt(firstSide));
    expect(dealt.tapeCount).to.equal(BigInt(count));
    expect(dealt.contaminatedCount).to.equal(BigInt(1 + contaminatedOffset));
    expect(dealt.items.flat()).to.deep.equal(items.map(BigInt));
    await expect(roulette.resolve(id, reveal.cleartexts, reveal.proof)).to.be.revertedWithCustomError(
      roulette,
      "NoOutcomePending",
    );
  });

  it("plays the deployed interface to a winner using the client loop", async function () {
    const [player, session] = await ethers.getSigners();
    await deployments.fixture(["Games"], { keepExistingDeployments: true });
    const pve = await deployments.get("StaticRoulette");
    const roulette = await ethers.getContractAt("StaticRoulette", pve.address);
    const chips = await ethers.getContractAt("StaticChips", await roulette.chips());
    const leaderboard = await ethers.getContractAt("StaticLeaderboard", await roulette.leaderboard());
    expect(await chips.houseRecipient()).to.equal(pve.address);
    expect(await leaderboard.pveWriter()).to.equal(pve.address);
    expect(await leaderboard.pvpWriter()).to.equal((await deployments.get("StaticRouletteArena")).address);
    const actions: string[] = [];
    await playFullGame(roulette, player, ({ action }) => actions.push(action), undefined, session);
    expect(actions).to.include("resolve");
  });
});
