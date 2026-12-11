import { FhevmType } from "@fhevm/hardhat-plugin";
import { time } from "@nomicfoundation/hardhat-network-helpers";
import { expect } from "chai";
import type { Signer } from "ethers";
import { ethers, fhevm } from "hardhat";
import { confirmed } from "../duel-client";
import { expectDenied } from "../duel-fixture";

const CHIP = 10n ** 6n;
const FAUCET_AMOUNT = 1_000n * CHIP;

async function deployChips() {
  const [owner, alice, bob, operator] = await ethers.getSigners();
  const chips = await ethers.deployContract("StaticChips");
  await chips.waitForDeployment();
  const address = await chips.getAddress();
  await fhevm.assertCoprocessorInitialized(address, "StaticChips");

  function decrypt(handle: string, signer: Signer) {
    return fhevm.userDecryptEuint(FhevmType.euint64, handle, address, signer);
  }

  async function balance(signer: Signer) {
    return decrypt(await chips.confidentialBalanceOf(await signer.getAddress()), signer);
  }

  async function input(signer: Signer, amount: bigint) {
    return fhevm
      .createEncryptedInput(address, await signer.getAddress())
      .add64(amount)
      .encrypt();
  }

  return { chips, owner, alice, bob, operator, decrypt, balance, input };
}

describe("StaticChips", function () {
  before(function () {
    if (!fhevm.isMock) this.skip();
  });

  it("transfers encrypted input and shares the actual transfer with the participants", async function () {
    const { chips, alice, bob, decrypt, balance, input } = await deployChips();
    expect(await chips.name()).to.equal("Static Chips");
    expect(await chips.symbol()).to.equal("CHIP");
    expect(await chips.decimals()).to.equal(6n);

    await chips.connect(alice).faucet();
    const amount = 20n * CHIP;
    const { handles, inputProof } = await input(alice, amount);
    const receipt = await confirmed(
      chips.connect(alice)["confidentialTransfer(address,bytes32,bytes)"](bob, handles[0], inputProof),
    );
    const transfers = await chips.queryFilter(chips.filters.ConfidentialTransfer(alice, bob), receipt.blockNumber);

    expect(transfers).to.have.length(1);
    const { amount: transferred } = transfers[0].args;
    expect(await decrypt(transferred, alice)).to.equal(amount);
    expect(await decrypt(transferred, bob)).to.equal(amount);
    expect(await balance(alice)).to.equal(FAUCET_AMOUNT - amount);
    expect(await balance(bob)).to.equal(amount);
  });

  it("moves encrypted zero for insufficient balances, including an unfunded sender", async function () {
    const { chips, alice, bob, operator, decrypt, balance, input } = await deployChips();
    await chips.connect(alice).faucet();
    await chips.connect(bob).faucet();

    for (const sender of [alice, operator]) {
      const { handles, inputProof } = await input(sender, FAUCET_AMOUNT + 1n);
      const receipt = await confirmed(
        chips.connect(sender)["confidentialTransfer(address,bytes32,bytes)"](bob, handles[0], inputProof),
      );
      const [transfer] = await chips.queryFilter(chips.filters.ConfidentialTransfer(sender, bob), receipt.blockNumber);
      expect(await decrypt(transfer.args.amount, sender)).to.equal(0n);
    }

    expect(await balance(alice)).to.equal(FAUCET_AMOUNT);
    expect(await balance(bob)).to.equal(FAUCET_AMOUNT);
    expect(await balance(operator)).to.equal(0n);
  });

  it("lets the game spend and pay with handle overloads using the actual deposit", async function () {
    const { chips, alice, bob, balance } = await deployChips();
    const escrow = await ethers.deployContract("ChipEscrowHarness");
    await escrow.waitForDeployment();
    await chips.connect(alice).faucet();
    await chips.connect(alice).setOperator(escrow, (await time.latest()) + 60);

    await escrow.connect(alice).escrowAndPay(chips, bob, 15n * CHIP);
    expect(await balance(alice)).to.equal(985n * CHIP);
    expect(await balance(bob)).to.equal(15n * CHIP);

    await escrow.connect(alice).escrowAndPay(chips, bob, 1_000n * CHIP);
    expect(await balance(alice)).to.equal(985n * CHIP);
    expect(await balance(bob)).to.equal(15n * CHIP);
  });

  it("allows operator transfers through the expiry timestamp", async function () {
    const { chips, alice, bob, operator, balance, input } = await deployChips();
    await chips.connect(alice).faucet();
    const { handles, inputProof } = await input(operator, CHIP);
    const transfer = () =>
      chips
        .connect(operator)
        ["confidentialTransferFrom(address,address,bytes32,bytes)"](alice, bob, handles[0], inputProof);

    expect(await chips.isOperator(alice, operator)).to.equal(false);
    expect(await chips.isOperator(alice, alice)).to.equal(true);
    await expect(transfer()).to.be.revertedWithCustomError(chips, "ERC7984UnauthorizedSpender");

    const expiry = (await time.latest()) + 60;
    await chips.connect(alice).setOperator(operator, expiry);
    expect(await chips.isOperator(alice, operator)).to.equal(true);
    await time.setNextBlockTimestamp(expiry);
    await transfer();
    expect(await balance(bob)).to.equal(CHIP);

    await time.setNextBlockTimestamp(expiry + 1);
    await expect(transfer()).to.be.revertedWithCustomError(chips, "ERC7984UnauthorizedSpender");
    expect(await chips.isOperator(alice, operator)).to.equal(false);
  });

  it("grants 1,000 CHIP per address every 24 hours", async function () {
    const { chips, alice, bob, balance } = await deployChips();
    await chips.connect(alice).faucet();
    const nextClaim = await chips.nextFaucetAt(alice);
    expect(nextClaim).to.equal(BigInt(await time.latest()) + 86_400n);
    await chips.connect(bob).faucet();

    await time.setNextBlockTimestamp(nextClaim - 1n);
    await expect(chips.connect(alice).faucet())
      .to.be.revertedWithCustomError(chips, "FaucetCooldown")
      .withArgs(nextClaim);
    await time.setNextBlockTimestamp(nextClaim);
    await chips.connect(alice).faucet();
    expect(await balance(alice)).to.equal(2n * FAUCET_AMOUNT);
    expect(await balance(bob)).to.equal(FAUCET_AMOUNT);
  });

  it("lets the owner initialize the bankroll once without locking a failed mint", async function () {
    const { chips, owner, alice, bob, balance } = await deployChips();
    const escrow = await ethers.deployContract("ChipEscrowHarness");
    const recipient = await escrow.getAddress();
    await escrow.waitForDeployment();
    const bankroll = 10_000_000n * CHIP;

    await expect(chips.connect(alice).mint(recipient, bankroll))
      .to.be.revertedWithCustomError(chips, "OwnableUnauthorizedAccount")
      .withArgs(alice);
    await expect(chips.connect(owner).mint(bob, bankroll))
      .to.be.revertedWithCustomError(chips, "HouseRecipientHasNoCode")
      .withArgs(bob);
    expect(await chips.houseRecipient()).to.equal(ethers.ZeroAddress);
    await chips.connect(alice).faucet();
    await expect(chips.connect(owner).mint(recipient, (1n << 64n) - 1n)).to.be.revertedWithPanic(0x11);
    expect(await chips.houseRecipient()).to.equal(ethers.ZeroAddress);
    await chips.connect(owner).mint(recipient, bankroll);
    expect(await chips.houseRecipient()).to.equal(recipient);
    const houseBalance = await chips.confidentialBalanceOf(recipient);
    expect(await fhevm.debugger.decryptEuint(FhevmType.euint64, houseBalance)).to.equal(bankroll);
    await expect(chips.connect(owner).mint(recipient, bankroll)).to.be.revertedWithCustomError(
      chips,
      "HouseAlreadyFunded",
    );
    await chips.connect(bob).faucet();
    expect(await balance(bob)).to.equal(FAUCET_AMOUNT);
  });

  it("preserves the faucet claim when the amount cannot fit in the encrypted supply", async function () {
    const { chips, alice } = await deployChips();
    const escrow = await ethers.deployContract("ChipEscrowHarness");
    await escrow.waitForDeployment();
    await chips.mint(escrow, (1n << 64n) - 1n);
    await expect(chips.connect(alice).faucet()).to.be.revertedWithPanic(0x11);
    expect(await chips.nextFaucetAt(alice)).to.equal(0n);
  });

  it("lets only the balance holder decrypt their balance, including after an operator transfer", async function () {
    const { chips, owner, alice, bob, operator, decrypt, balance, input } = await deployChips();

    await chips.connect(alice).faucet();
    await chips.connect(bob).faucet();
    const initial = await chips.confidentialBalanceOf(alice);
    expect(await decrypt(initial, alice)).to.equal(FAUCET_AMOUNT);
    await expectDenied(decrypt(initial, bob));

    await chips.connect(alice).setOperator(operator, (await time.latest()) + 60);
    const { handles, inputProof } = await input(operator, CHIP);
    await chips
      .connect(operator)
      ["confidentialTransferFrom(address,address,bytes32,bytes)"](alice, bob, handles[0], inputProof);

    expect(await balance(alice)).to.equal(FAUCET_AMOUNT - CHIP);
    const updated = await chips.confidentialBalanceOf(alice);
    for (const other of [owner, bob, operator]) {
      await expectDenied(decrypt(updated, other));
    }
    await expectDenied(fhevm.publicDecryptEuint(FhevmType.euint64, updated));
  });
});
