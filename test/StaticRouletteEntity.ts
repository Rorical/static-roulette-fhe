import { expect } from "chai";
import { fhevm } from "hardhat";

import { confirmed, decryptPending, Item, Pending } from "./duel-client";
import { configure, deployHarness, expectDenied, measureHcu, play, resolve, setFixtureRolls } from "./duel-fixture";

describe("StaticRoulette entity", function () {
  before(function () {
    if (!fhevm.isMock) this.skip();
  });

  it("uses public priorities in order and gives neither signer private read access", async function () {
    const { roulette, player, outsider } = await deployHarness();
    const id = await configure(roulette, [true, false, false, true], {
      activeSide: 1,
      items: [
        [Item.Amp, Item.Overwrite, Item.Amp],
        [Item.Oscilloscope, Item.Monitor, Item.Jammer, Item.Grapple, Item.Earplugs],
      ],
      sanity: [5, 4],
    });
    const receipts = [await confirmed(roulette.connect(outsider).advanceEntity(id))];
    expect((await roulette.getPending(id)).item).to.equal(BigInt(Item.Grapple));
    receipts.push(await resolve(roulette, id));
    expect((await roulette.getPending(id)).item).to.equal(BigInt(Item.Monitor));
    receipts.push(await resolve(roulette, id));
    const uses = receipts.flatMap((receipt) =>
      receipt.logs.flatMap((log) => {
        const event = roulette.interface.parseLog(log);
        return event?.name === "ItemUsed" ? [Number(event.args.item)] : [];
      }),
    );
    expect(uses).to.deep.equal([Item.Earplugs, Item.Grapple, Item.Jammer, Item.Monitor, Item.Oscilloscope]);
    const game = await roulette.getGame(id);
    expect(game.sanity).to.deep.equal([5n, 5n]);
    expect(game.jammed).to.deep.equal([true, false]);
    expect(game.knownMask[0]).to.equal(0n);
    expect(game.knownMask[1] & 1n).to.equal(1n);
    expect((await decryptPending(roulette, id)).value).to.equal(33n);

    const address = await roulette.getAddress();
    for (const handle of (await roulette.tapeHandles(id)).contaminated) {
      await expectDenied(fhevm.userDecryptEbool(handle, address, player));
      await expectDenied(fhevm.userDecryptEbool(handle, address, outsider));
      await expectDenied(fhevm.publicDecryptEbool(handle));
    }
  });

  it("skips jammer against a single item, scope on a known head and amp when tied", async function () {
    const { roulette } = await deployHarness();
    const items = [Item.Jammer, Item.Oscilloscope, Item.Amp, Item.Degausser];
    const id = await configure(roulette, [true, false], {
      activeSide: 1,
      knownMask: [0, 1],
      items: [[Item.Amp], items],
    });
    await confirmed(roulette.advanceEntity(id));
    const game = await roulette.getGame(id);
    expect(game.items[1]).to.deep.equal(items.map(BigInt));
    expect((await decryptPending(roulette, id)).value).to.equal(33n);
  });

  for (const entry of [
    { title: "speaks on exactly half", tapes: [false, true], items: [], known: 0, sanity: [5, 5], expected: 32 },
    {
      title: "uses headphones below half",
      tapes: [true, false, false],
      items: [],
      known: 0,
      sanity: [5, 5],
      expected: 37,
    },
    {
      title: "ignores known future tapes",
      tapes: [false, true, true],
      items: [],
      known: 6,
      sanity: [5, 5],
      expected: 36,
    },
    {
      title: "prefers overwrite to degauss",
      tapes: [true, false],
      items: [Item.Degausser, Item.Overwrite],
      known: 0,
      sanity: [5, 5],
      expected: 12,
    },
    {
      title: "prefers degauss to amp when certain but head is unknown",
      tapes: [true, true],
      items: [Item.Degausser, Item.Overwrite, Item.Amp],
      known: 0,
      sanity: [4, 5],
      expected: 8,
    },
    {
      title: "uses amp on a certain lethal head",
      tapes: [true, false],
      items: [Item.Amp],
      known: 1,
      sanity: [2, 2],
      expected: 24,
    },
    {
      title: "uses amp when certain and ahead",
      tapes: [true, true],
      items: [Item.Amp],
      known: 0,
      sanity: [3, 4],
      expected: 24,
    },
  ]) {
    it(entry.title, async function () {
      const { roulette } = await deployHarness();
      const id = await configure(roulette, entry.tapes, {
        activeSide: 1,
        items: [[], entry.items],
        knownMask: [0, entry.known],
        sanity: [entry.sanity[0], entry.sanity[1]],
      });
      await confirmed(roulette.advanceEntity(id));
      const game = await roulette.getGame(id);
      expect(game.pending).to.equal(2n);
      expect((await decryptPending(roulette, id)).value).to.equal(BigInt(entry.expected));
    });
  }

  it("keeps all play bits clear for an item even when the eventual tape can double", async function () {
    const { roulette } = await deployHarness();
    const id = await configure(roulette, [true, false], {
      activeSide: 1,
      items: [[], [Item.Overwrite]],
      amplified: true,
    });
    await confirmed(roulette.advanceEntity(id));
    expect((await decryptPending(roulette, id)).value).to.equal(12n);
    await resolve(roulette, id);
    expect((await decryptPending(roulette, id)).value).to.equal(35n);
  });

  it("preserves the entity overwrite flag privately and skips amp when it changed the head", async function () {
    const { roulette, player, outsider } = await deployHarness();
    const id = await configure(roulette, [false, true], {
      activeSide: 1,
      items: [[], [Item.Overwrite, Item.Amp]],
      sanity: [4, 5],
    });
    await confirmed(roulette.advanceEntity(id));
    expect((await decryptPending(roulette, id)).value).to.equal(12n);
    await resolve(roulette, id);
    const game = await roulette.getGame(id);
    expect(game.knownMask).to.deep.equal([1n, 1n]);
    expect(game.items[1]).to.deep.equal([6n]);
    expect((await decryptPending(roulette, id)).value).to.equal(33n);
    const flag = (await roulette.tapeHandles(id)).overwritten[0];
    const address = await roulette.getAddress();
    await expectDenied(fhevm.userDecryptEbool(flag, address, player));
    await expectDenied(fhevm.userDecryptEbool(flag, address, outsider));
    await expectDenied(fhevm.publicDecryptEbool(flag));
  });

  it("degausses a public-priority last tape and stops before acting in the new round", async function () {
    const { roulette } = await deployHarness();
    const id = await configure(roulette, [true], { activeSide: 1, items: [[], [Item.Degausser]] });
    await confirmed(roulette.advanceEntity(id));
    await expect(resolve(roulette, id)).to.emit(roulette, "ItemUsed").withArgs(id, 1, Item.Degausser);
    const game = await roulette.getGame(id);
    expect(game.roundNumber).to.equal(2n);
    expect(game.activeSide).to.equal(1n);
    expect(game.pending).to.equal(0n);
  });

  it("commits each random replacement separately even when it redraws the same item", async function () {
    const { roulette, outsider } = await deployHarness();
    const id = await configure(roulette, [false], {
      activeSide: 1,
      knownMask: [0, 1],
      items: [[], [Item.Monitor]],
    });
    await setFixtureRolls(roulette, id, [8], ([item]) => item === Item.Monitor);
    await confirmed(roulette.connect(outsider).advanceEntity(id));
    const first = await decryptPending(roulette, id);
    await setFixtureRolls(roulette, id, [8], ([item]) => item === Item.Earplugs);
    const receipt = await resolve(roulette, id);
    const used = receipt.logs.filter((log) => roulette.interface.parseLog(log)?.name === "ItemUsed");
    expect(used).to.have.length(1);
    const paused = await roulette.getGame(id);
    expect([paused.head, paused.roundNumber, paused.activeSide, paused.pending]).to.deep.equal([
      0n,
      1n,
      1n,
      Pending.Item,
    ]);
    expect((await roulette.getPending(id)).item).to.equal(BigInt(Item.Monitor));
    await expect(roulette.resolve(id, first.cleartexts, first.proof)).to.be.reverted;
    await resolve(roulette, id);
    expect((await decryptPending(roulette, id)).value).to.equal(36n);
  });

  it("verifies exact deal counts and measures worst-case transaction HCU with margin", async function () {
    const { roulette, player } = await deployHarness();
    measureHcu("round start with eight tapes, including fixture setup", await confirmed(roulette.dealEight()));
    const dealt = await roulette.currentGameOf(player.address);
    const game = await roulette.getGame(dealt);
    const tapes = (await roulette.tapeHandles(dealt)).contaminated;
    const kinds = [];
    for (const handle of tapes) kinds.push(await fhevm.debugger.decryptEbool(handle));
    expect(game.tapeCount).to.equal(8n);
    expect(game.contaminatedCount).to.equal(BigInt(kinds.filter(Boolean).length));
    expect(game.items.map((items) => items.length)).to.deep.equal([2, 2]);

    const eight = [false, true, false, true, false, true, false, true];
    const items = [Item.Amp, Item.Overwrite];
    const decision = await configure(roulette, eight, {
      activeSide: 1,
      items: [[], items],
      sanity: [4, 5],
    });
    measureHcu("entity decision with eight unknown tapes", await confirmed(roulette.advanceEntity(decision)));

    const grapple = await configure(roulette, eight, {
      activeSide: 1,
      items: [[Item.Monitor], [Item.Grapple, ...items]],
      sanity: [4, 5],
    });
    await confirmed(roulette.advanceEntity(grapple));
    const committed = await roulette.getPending(grapple);
    expect([committed.kind, committed.item]).to.deep.equal([Pending.Item, BigInt(Item.Grapple)]);
    measureHcu(
      "resolve grapple and publish entity decision with eight unknown tapes",
      await resolve(roulette, grapple),
    );
    const continued = await roulette.getGame(grapple);
    expect(continued.items[0]).to.have.length(0);
    expect([continued.head, continued.tapeCount, continued.knownMask[1], continued.pending]).to.deep.equal([
      0n,
      8n,
      0n,
      Pending.Entity,
    ]);
    expect(continued.pendingSeed).not.to.equal(committed.handles[0]);

    const settlement = await configure(roulette, eight, { items: [[], items], sanity: [4, 5] });
    measureHcu("resolve and publish entity decision with seven unknown tapes", await play(roulette, settlement, true));
    expect((await roulette.getGame(settlement)).pending).to.equal(Pending.Entity);

    const last = await configure(roulette, [true]);
    await setFixtureRolls(roulette, last, [6], ([countOffset]) => countOffset === 5);
    await confirmed(roulette.play(last, true));
    measureHcu("resolve last tape and redeal eight tapes", await resolve(roulette, last));
    const redealt = await roulette.getGame(last);
    expect(redealt.tapeCount).to.equal(8n);
    expect(redealt.pending).to.equal(0n);
  });
});
