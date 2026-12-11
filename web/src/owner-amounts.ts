import { ZeroHash, type Contract, type Wallet } from "ethers";
import { Status, type GameView } from "./contract";
import { Decryption } from "./decryption";
import type { Handle } from "./decryption-worker";
import type { DuelSession } from "./duel-session";

export class OwnerAmounts {
  private readonly decryption: Decryption;
  private balance: string | null = null;
  private balanceRequest = 0;

  constructor(
    rpc: string,
    private readonly chip: Contract,
    private readonly owner: string,
    signer: Pick<Wallet, "signTypedData">,
    contracts: string[],
  ) {
    this.decryption = new Decryption(rpc, contracts, owner, signer);
  }

  get authorized(): boolean { return this.decryption.authorized; }
  get expiresAt(): number | undefined { return this.decryption.expiresAt; }

  get chipBalance(): string | null {
    return this.authorized ? this.balance : null;
  }

  dispose(): void {
    this.decryption.dispose();
  }

  async revealBalance(authorize: boolean): Promise<void> {
    if (!authorize && !this.authorized) return;
    const request = ++this.balanceRequest;
    this.balance = null;
    const handle: Handle = await this.chip.confidentialBalanceOf(this.owner);
    const handles = handle === ZeroHash ? [] : [handle];
    const values = await this.decryption.privateValues(String(this.chip.target), handles, authorize);
    if (request === this.balanceRequest) {
      this.balance = handle === ZeroHash ? "0" : values.get(handle)?.toString() ?? null;
    }
  }

  async revealGame(game: DuelSession, view: GameView): Promise<object[]> {
    if (!this.authorized) return [];
    const gameId = game.id;
    const identity = { mode: game.mode, gameId: gameId.toString() };
    const seat = view.owner.indexOf(this.owner);
    if (seat < 0) return [];
    const finished = view.status === Status.Finished;
    const won = view.winner === seat;
    if (!won && game.mode !== "pve") return finished ? [{ type: "payout", ...identity, won, amount: "0" }] : [];
    const [stakes, payout] = await game.duel.stakeHandles(gameId) as [Handle[], Handle];
    const stake = game.mode === "pve" ? stakes[seat] : ZeroHash;
    const handles = [stake, won ? payout : ZeroHash].filter((handle): handle is Handle => handle !== ZeroHash);
    const values = await this.decryption.privateValues(game.address, handles, false);
    const messages: object[] = [];
    const accepted = values.get(stake as Handle);
    if (accepted !== undefined) messages.push({ type: "stake", ...identity, amount: accepted.toString() });
    if (finished) {
      messages.push({
        type: "payout", ...identity, won, amount: won ? values.get(payout)?.toString() ?? null : "0",
      });
    }
    return messages;
  }
}
