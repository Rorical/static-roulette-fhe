import {
  Contract, FetchRequest, JsonRpcProvider, Wallet, parseEther, toQuantity,
  type TransactionReceipt,
} from "ethers";
import { Achievements, achievementsAbi, type AchievementGame } from "./achievements";
import { BurnerTransactions } from "./burner-transactions";
import {
  SEPOLIA_ID, Status, arenaAbi, chipAbi, leaderboardAbi, pveAbi, toView, type GameView, type Mode,
} from "./contract";
import { InterfaceError } from "./deadline";
import { DEAL_GAS, DuelSession } from "./duel-session";
import { leaderboardPage } from "./leaderboard";
import { MainWallet } from "./main-wallet";
import { OwnerAmounts } from "./owner-amounts";
import { TransactionJournal, type OwnerIntent, type PendingTransaction } from "./transaction-journal";

const FUND_AMOUNT = parseEther("0.01");
const MINIMUM_BALANCE = parseEther("0.0001");
const OPERATOR_SECONDS = 30 * 24 * 60 * 60;
const LEGACY_BURNER = "static-roulette:sepolia:burner:v1";

export interface Addresses {
  pve: string;
  arena: string;
  chip: string;
  leaderboard: string;
  achievements: string;
}

interface Player {
  key: string;
  wallet: MainWallet;
  burner: Wallet;
  journal: TransactionJournal;
  transactions: BurnerTransactions;
  legacy?: TransactionJournal;
  amounts: OwnerAmounts;
  games: Record<Mode, DuelSession>;
  mode?: Mode;
  balance?: bigint;
  needsTopUp: boolean;
  balanceCheckedAt?: number;
  fundingSeed?: string;
  expiryTimer?: ReturnType<typeof setTimeout>;
  balanceRetry?: ReturnType<typeof setTimeout>;
  achievementChecks: Set<string>;
  operator: { pve: boolean; arena: boolean };
}

export class ChainSession {
  private readonly provider: JsonRpcProvider;
  private readonly chip: Contract;
  private readonly leaderboard: Contract;
  private readonly achievements: Achievements;
  private configured = false;
  private player?: Player;
  private generation = 0;

  constructor(
    private readonly rpc: string,
    private readonly addresses: Addresses,
    private readonly emit: (message: object) => void,
  ) {
    const request = new FetchRequest(rpc);
    request.timeout = 30_000;
    this.provider = new JsonRpcProvider(request, SEPOLIA_ID, { staticNetwork: true, cacheTimeout: -1 });
    this.chip = new Contract(addresses.chip, chipAbi, this.provider);
    this.leaderboard = new Contract(addresses.leaderboard, leaderboardAbi, this.provider);
    this.achievements = new Achievements(new Contract(addresses.achievements, achievementsAbi, this.provider), {
      pve: addresses.pve, pvp: addresses.arena,
    });
  }

  get walletGeneration(): number { return this.generation; }
  get walletAddress(): string | undefined { return this.player?.wallet.address; }

  get displayedView(): GameView | undefined {
    return this.player && this.selected(this.player)?.view;
  }

  retryReads(): void {
    if (this.player) this.selected(this.player)?.retryReads();
  }

  get observing(): boolean {
    return this.player?.mode === "pvp" && this.player.games.pvp.observing;
  }

  invalidateWallet(): void {
    this.generation++;
    const player = this.player;
    if (!player) return;
    this.player = undefined;
    for (const game of Object.values(player.games)) game.dispose();
    clearTimeout(player.expiryTimer);
    clearTimeout(player.balanceRetry);
    player.amounts.dispose();
    this.emitWallet();
    this.emit({ type: "session", funded: false, hasGame: false });
    this.emit({ type: "deskReset" });
  }

  private async configure(): Promise<void> {
    if (this.configured) return;
    if (BigInt(await this.provider.send("eth_chainId", [])) !== SEPOLIA_ID) {
      throw new InterfaceError("ERR_RPC_CHAIN");
    }
    const codes = await Promise.all(Object.values(this.addresses).map((address) => this.provider.getCode(address)));
    if (codes.includes("0x")) throw new InterfaceError("ERR_NO_CONTRACT");
    await this.achievements.verifySources(this.addresses.leaderboard);
    this.configured = true;
  }

  async connect(prompt: boolean): Promise<void> {
    const account = await MainWallet.account(prompt);
    if (this.player?.wallet.address === account?.address) return;
    this.invalidateWallet();
    if (!account) return;
    const { address, injected } = account;
    // Keep the existing journal namespace when an additional contract is configured.
    const { pve, arena, chip, leaderboard } = this.addresses;
    const key = ["static-roulette", SEPOLIA_ID, pve, arena, chip, leaderboard, address].join(":");
    const burnerKey = ["static-roulette", SEPOLIA_ID, "burner", address].join(":");
    const legacyOwner = localStorage.getItem(LEGACY_BURNER + ":owner");
    const legacyKey = !legacyOwner || legacyOwner === address ? localStorage.getItem(LEGACY_BURNER) : null;
    const burner = new Wallet(localStorage.getItem(burnerKey) ?? legacyKey ?? Wallet.createRandom().privateKey, this.provider);
    localStorage.setItem(burnerKey, burner.privateKey);
    if (legacyKey && !legacyOwner) localStorage.setItem(LEGACY_BURNER + ":owner", address);
    const journal = new TransactionJournal(this.provider, key + ":pending:" + burner.address);
    const legacy = legacyKey ? new TransactionJournal(this.provider, LEGACY_BURNER + ":pending:" + burner.address) : undefined;
    const generation = this.generation;
    const wallet = new MainWallet(address, injected, journal, () => generation === this.generation);
    const transactions = new BurnerTransactions(this.provider, burner, journal);
    const amounts = new OwnerAmounts(this.rpc, this.chip, address, wallet, [
      this.addresses.chip, this.addresses.pve, this.addresses.arena,
    ]);
    const game = (mode: Mode, contract: string, abi: string[]) => new DuelSession(
      this.rpc, this.provider, new Contract(contract, abi, burner), contract, mode, address, burner, transactions,
      (message) => {
        if (this.player?.mode === mode && generation === this.generation) this.emit(message);
      },
      (duel, view) => { void this.revealGame(duel, view).catch(() => {}); },
      () => generation === this.generation,
      () => { if (this.player?.mode === mode && generation === this.generation) this.updateBalance(this.player); },
    );
    this.player = {
      key, burner, journal, legacy, wallet, transactions, amounts,
      games: { pve: game("pve", this.addresses.pve, pveAbi), pvp: game("pvp", this.addresses.arena, arenaAbi) },
      operator: { pve: false, arena: false }, needsTopUp: false, achievementChecks: new Set(),
    };
  }

  async prepare(): Promise<boolean> {
    await this.configure();
    const player = this.player;
    if (!player) return false;
    const { journal, pending } = this.pendingWrite(player);
    if (!pending) return false;
    if (!pending.hash) throw new InterfaceError("ERR_WALLET_PENDING");
    await this.readSession(player);
    this.selected(player)?.showRecovery(pending);
    const receipt = await journal.recover(pending);
    if (pending.signed) player.transactions.invalidateNonce();
    if (pending.intent === "fund" && receipt?.status === 1) player.needsTopUp = false;
    if (this.player !== player) return true;
    await this.recoverGame(player, pending, receipt);
    await this.readSession(player);
    if (this.player !== player) return true;
    if (receipt?.status !== 1 && !this.superseded(player, pending)) {
      throw new InterfaceError("ERR_TX_FAILED");
    }
    if (pending.intent === "claimAchievement") {
      this.emit({ type: "achievementClaimRecovered", address: player.wallet.address });
    }
    if (this.selected(player)?.view?.status !== Status.Finished) this.updateBalance(player);
    return true;
  }

  private async recoverGame(player: Player, pending: PendingTransaction, receipt: TransactionReceipt | null) {
    if (!receipt || !pending.game || (receipt.status !== 1 && pending.intent !== "resolve")) return;
    const contract = pending.game.contract;
    const game = Object.values(player.games).find(({ address }) => address === contract);
    if (!game || this.selected(player) !== game) return;
    if (["startGame", "enterQueue", "createPrivate", "joinPrivate"].includes(pending.intent)) {
      await game.afterEntry(receipt, pending.intent === "joinPrivate" ? BigInt(pending.game.id) : undefined);
    } else if (game.id === BigInt(pending.game.id)) {
      await game.applyReceipt(receipt);
    }
  }

  private pendingWrite(player: Player) {
    const journal = player.legacy?.read() ? player.legacy : player.journal;
    return { journal, pending: journal.read() };
  }

  private requestId(pending: PendingTransaction): string {
    return pending.walletRequest?.id ?? `legacy:${pending.sender}:${pending.unseenSince ?? 0}`;
  }

  publishWalletRequest(): void {
    if (!this.player) return;
    const { pending } = this.pendingWrite(this.player);
    if (pending && !pending.hash) {
      this.emit({ type: "walletRequest", id: this.requestId(pending), intent: pending.intent,
        canIdentify: !!pending.walletRequest, providerOutstanding: MainWallet.isOutstanding(this.requestId(pending)) });
    }
  }

  async recoverWalletRequest(id: string, hash: string): Promise<void> {
    if (MainWallet.isOutstanding(id)) throw new InterfaceError("ERR_WALLET_PENDING");
    const { journal } = this.pendingWrite(this.owner());
    await journal.identifyWalletRequest(id, hash);
    if (!await this.prepare()) throw new InterfaceError("ERR_TX_PENDING");
  }

  abandonWalletRequest(id: string): void {
    const { pending } = this.pendingWrite(this.owner());
    if (!pending || pending.hash || this.requestId(pending) !== id) throw new InterfaceError("ERR_INPUT");
    // EIP-1193 cannot confirm popup dismissal after a reload or from another tab.
    throw new InterfaceError("ERR_WALLET_PENDING");
  }

  private superseded(player: Player, pending: PendingTransaction): boolean {
    if (!pending.game || !["resolve", "advanceEntity", "claimTimeout"].includes(pending.intent)) return false;
    const game = pending.game.contract === this.addresses.pve ? player.games.pve : player.games.pvp;
    return !!game.view && (game.id.toString() !== pending.game.id || game.view.status !== Status.Playing ||
      game.view.pendingSeed !== pending.game.pendingSeed);
  }

  async resume(mode?: Mode, progress = true, reopen = false): Promise<void> {
    await this.configure();
    const player = this.player;
    if (!player) {
      this.emitWallet();
      this.emit({ type: "session", funded: false, hasGame: false });
      return;
    }
    const selected = this.selected(player);
    if (mode) this.select(player, mode);
    // An explicit resume may come from a lobby that has cleared its copy of the desk.
    if (reopen && selected === this.selected(player)) selected?.reopen();
    const game = await this.readSession(player);
    if (progress && this.funded(player)) await game?.progress();
  }

  resetProgress(keepPendingTransaction: boolean): void {
    if (this.player) this.selected(this.player)?.resetProgress(keepPendingTransaction);
  }

  async observe(): Promise<boolean | undefined> {
    const player = this.player;
    if (!player || !this.observing) return;
    const game = player.games.pvp;
    await game.sync(await game.currentId());
    const seed = game.view?.pending ? game.view.pendingSeed : undefined;
    const newPending = seed !== undefined && seed !== player.fundingSeed;
    if (!this.funded(player) && (newPending || Date.now() - (player.balanceCheckedAt ?? 0) >= 6_000)) {
      await this.readSession(player);
    }
    player.fundingSeed = seed;
    if (this.player !== player || !game.view?.pending || !this.funded(player)) return;
    await this.prepare();
    return game.progress();
  }

  private async readSession(player: Player): Promise<DuelSession | undefined> {
    const { games, burner, wallet } = player;
    const [pveId, arenaId, balance, pve, arena] = await Promise.all([
      games.pve.currentId(), games.pvp.currentId(), this.provider.getBalance(burner.address),
      this.chip.isOperator(wallet.address, this.addresses.pve) as Promise<boolean>,
      this.chip.isOperator(wallet.address, this.addresses.arena) as Promise<boolean>,
    ]);
    if (this.player !== player) return;
    if (!player.mode) {
      const saved = localStorage.getItem(player.key + ":mode");
      const arenaStatus = arenaId ? Number((await games.pvp.duel.getGame(arenaId)).status) : Status.None;
      if (this.player !== player) return;
      const showArena = arenaId && (saved === "pvp" || !pveId ||
        arenaStatus === Status.Waiting || arenaStatus === Status.Playing);
      this.select(player, showArena ? "pvp" : "pve");
    }
    const game = this.selected(player)!;
    const id = game.mode === "pve" ? pveId : arenaId;
    if (player.balance === undefined || balance > player.balance) player.needsTopUp = false;
    player.balance = balance;
    player.balanceCheckedAt = Date.now();
    player.operator = { pve, arena };
    this.emitWallet();
    this.emit({ type: "session", funded: this.funded(player), hasGame: Boolean(id) });
    if (this.funded(player) && (id || game.id)) game.warm();
    await game.sync(id);
    return game;
  }

  private selected(player: Player): DuelSession | undefined {
    return player.mode ? player.games[player.mode] : undefined;
  }

  private select(player: Player, mode: Mode): void {
    if (player.mode !== mode) {
      player.mode = mode;
      player.games[mode].reopen();
      localStorage.setItem(player.key + ":mode", mode);
    }
  }

  requireTopUp(): void {
    if (this.player) {
      this.player.needsTopUp = true;
      this.emitWallet();
    }
  }

  private funded(player: Player): boolean {
    return (player.balance ?? 0n) >= MINIMUM_BALANCE && !player.needsTopUp;
  }

  private emitWallet(): void {
    const player = this.player;
    this.emit({
      type: "wallet", address: player?.wallet.address ?? null, connected: !!player,
      operator: player?.operator ?? { pve: false, arena: false },
      chipBalance: player?.amounts.chipBalance ?? null, sessionFunded: !!player && this.funded(player),
    });
  }

  private owner(): Player {
    if (!this.player) throw new InterfaceError("ERR_NO_WALLET");
    return this.player;
  }

  async fund(): Promise<void> {
    const player = this.owner();
    const balance = await this.provider.getBalance(player.burner.address);
    if (balance < MINIMUM_BALANCE || (player.needsTopUp && balance <= (player.balance ?? balance))) {
      await player.wallet.send("fund", { to: player.burner.address, value: toQuantity(FUND_AMOUNT) });
      player.needsTopUp = false;
    }
    await this.resume();
  }

  async faucet(): Promise<void> {
    const player = this.owner();
    await this.ownerCall(player, this.chip, "faucet", []);
    this.updateBalance(player);
    this.emitWallet();
  }

  async approveOperator(mode: "pve" | "arena", approved = true): Promise<void> {
    const player = this.owner();
    const operator = this.addresses[mode];
    if (!approved || !await this.chip.isOperator(player.wallet.address, operator)) {
      const block = await this.provider.getBlock("latest");
      if (!block) throw new InterfaceError("ERR_CHAIN");
      await this.ownerCall(player, this.chip, "setOperator", [operator, approved ? block.timestamp + OPERATOR_SECONDS : 0]);
    }
    await this.readSession(player);
  }

  async startPve(amount: bigint, replacementId?: bigint): Promise<void> {
    const player = this.owner();
    const game = player.games.pve;
    const expected = game.id;
    const current = await game.currentId();
    if (current !== expected || (replacementId !== undefined && replacementId !== expected) ||
        (game.view?.status === Status.Playing && replacementId !== expected)) {
      await this.resume("pve", true, true);
      return;
    }
    if (expected !== 0n) {
      const status = Number((await game.duel.getGame(expected)).status);
      if (status !== Status.Playing && status !== Status.Finished && status !== Status.Abandoned) {
        throw new InterfaceError("ERR_CHAIN");
      }
      if (status === Status.Playing && replacementId !== expected) {
        await this.resume("pve", true, true);
        return;
      }
    }
    await this.requireOperator(player, "pve");
    const { handle, proof } = await game.encryptStake(amount);
    // Recheck after proving the input. Another desk can commit a start during encryption.
    if (await game.currentId() !== expected) {
      await this.resume("pve", true, true);
      return;
    }
    await this.enter(player, game, "startGame", [handle, proof, player.burner.address, expected]);
  }

  async arenaEntry(intent: "enterQueue" | "createPrivate" | "joinPrivate", input: number | bigint): Promise<void> {
    const player = this.owner();
    const game = player.games.pvp;
    const current = await game.currentId();
    const view = current ? toView(await game.duel.getGame(current)) : undefined;
    if (view?.status === Status.Waiting || view?.status === Status.Playing) {
      await this.resume("pvp", true, true);
      return;
    }
    if (intent === "joinPrivate") {
      const invite = toView(await game.duel.getGame(input));
      if (!invite.privateGame || invite.status !== Status.Waiting || invite.owner[0] === player.wallet.address) {
        throw new InterfaceError("ERR_NO_GAME");
      }
    }
    await this.requireOperator(player, "arena");
    await this.enter(player, game, intent, [input, player.burner.address],
      intent === "joinPrivate" ? BigInt(input) : undefined);
  }

  private async enter(player: Player, game: DuelSession, intent: OwnerIntent, args: unknown[], id?: bigint) {
    let receipt: TransactionReceipt;
    try {
      receipt = await this.ownerCall(player, game.duel, intent, args, {
        contract: game.address, id: (id ?? game.id).toString(),
      });
    } catch (error) {
      if (!(error instanceof InterfaceError) || error.message !== "ERR_TX_FAILED") throw error;
      const current = await game.currentId();
      if (!current || current === game.id) throw error;
      await this.resume(game.mode, true, true);
      return;
    }
    if (this.player !== player) return;
    this.select(player, game.mode);
    await game.afterEntry(receipt, id);
    this.updateBalance(player);
    if (this.funded(player)) await game.progress();
  }

  async cancelQueue(id: bigint): Promise<void> {
    const player = this.owner();
    const game = player.games.pvp;
    if (!id || id !== game.id) return;
    const view = await game.sync(await game.currentId());
    if (game.id !== id || view?.status !== Status.Waiting) {
      if (this.funded(player)) await game.progress();
      return;
    }
    let receipt: TransactionReceipt;
    try {
      receipt = await this.ownerCall(player, game.duel, "cancelQueue", [id], { contract: game.address, id: id.toString() });
    } catch (error) {
      if (!(error instanceof InterfaceError) || error.message !== "ERR_TX_FAILED") throw error;
      if ((await game.sync(await game.currentId()))?.status === Status.Waiting) throw error;
      if (this.funded(player)) await game.progress();
      return;
    }
    await game.applyReceipt(receipt);
    this.updateBalance(player);
  }

  async claimTimeout(gameId: bigint): Promise<void> {
    const game = this.owner().games.pvp;
    await game.claimTimeout(gameId);
  }

  async move(method: "play" | "useItem", argument: number | boolean): Promise<void> {
    const player = this.owner();
    const game = this.selected(player);
    if (!game) throw new InterfaceError("ERR_NO_GAME");
    await game.move(method, argument);
    if (game.view?.status === Status.Abandoned && game.mode === "pve") await this.resume("pve");
  }

  private async requireOperator(player: Player, mode: "pve" | "arena"): Promise<void> {
    if (!await this.chip.isOperator(player.wallet.address, this.addresses[mode])) {
      await this.readSession(player);
      throw new InterfaceError("ERR_OPERATOR");
    }
  }

  private ownerCall(
    player: Player, contract: Contract, intent: OwnerIntent, args: unknown[], game?: PendingTransaction["game"],
  ) {
    if (this.player !== player) throw new InterfaceError("ERR_NO_WALLET");
    return player.wallet.send(intent, {
      to: String(contract.target), data: contract.interface.encodeFunctionData(intent, args),
      ...(game ? { gas: toQuantity(DEAL_GAS) } : {}),
    }, game);
  }

  private updateBalance(player: Player, retry = false): void {
    clearTimeout(player.balanceRetry);
    if (!player.amounts.authorized) return;
    const refresh = this.refreshBalance(player, false, retry);
    // revealBalance clears the cached balance before its first network read.
    if (retry) this.emitWallet();
    void refresh.catch(() => {
      if (retry) this.scheduleBalanceRetry(player);
    });
  }

  private scheduleBalanceRetry(player: Player): void {
    if (this.player !== player || !player.amounts.authorized) return;
    clearTimeout(player.balanceRetry);
    player.balanceRetry = setTimeout(() => this.updateBalance(player, true), 5_000);
  }

  async revealBalance(): Promise<void> {
    const player = this.owner();
    clearTimeout(player.balanceRetry);
    const game = this.selected(player);
    try {
      await this.refreshBalance(player, true);
    } catch (error) {
      if (game?.view?.status === Status.Finished) this.scheduleBalanceRetry(player);
      throw error;
    }
    if (game?.view) await this.revealGame(game, game.view, true);
  }

  private async refreshBalance(player: Player, authorize: boolean, balanceOnly = false): Promise<void> {
    try {
      await player.amounts.revealBalance(authorize);
    } catch (error) {
      if (!balanceOnly && this.player === player) this.sealGameAmounts(player);
      throw error;
    } finally {
      if (this.player === player) {
        this.emitWallet();
        this.scheduleExpiry(player);
      }
    }
  }

  private scheduleExpiry(player: Player): void {
    clearTimeout(player.expiryTimer);
    const expires = player.amounts.expiresAt;
    if (expires === undefined) return;
    player.expiryTimer = setTimeout(() => {
      if (this.player !== player) return;
      this.emitWallet();
      this.sealGameAmounts(player);
    }, Math.max(0, expires - Date.now()));
  }

  private sealGameAmounts(player: Player): void {
    const game = this.selected(player);
    const view = game?.view;
    if (!game || !view) return;
    const identity = { mode: game.mode, gameId: game.id.toString() };
    if (game.mode === "pve") this.emit({ type: "stake", ...identity, amount: null });
    if (view.status === Status.Finished) {
      const won = view.owner[view.winner] === player.wallet.address;
      this.emit({ type: "payout", ...identity, won, amount: null });
    }
  }

  private async revealGame(game: DuelSession, view: GameView, explicit = false): Promise<void> {
    const player = this.player;
    if (!player || this.selected(player) !== game) return;
    const id = game.id;
    const finished = view.status === Status.Finished;
    if (finished && !explicit) {
      void this.checkAchievements(player, { mode: game.mode, gameId: id.toString() });
      this.updateBalance(player, true);
      const won = view.owner[view.winner] === player.wallet.address;
      this.emit({ type: "payout", gameId: id.toString(), mode: game.mode, won, amount: null });
    }
    const isCurrent = () => this.player === player && this.selected(player) === game && game.id === id;
    try {
      const messages = await player.amounts.revealGame(game, view);
      if (!isCurrent() || !player.amounts.authorized) return;
      for (const message of messages) this.emit(message);
    } catch (error) {
      if (isCurrent()) {
        this.emitWallet();
        this.sealGameAmounts(player);
      }
      throw error;
    }
  }

  private async checkAchievements(player: Player, game: AchievementGame): Promise<void> {
    const key = `${game.mode}:${game.gameId}`;
    if (player.achievementChecks.has(key)) return;
    player.achievementChecks.add(key);
    try {
      const ids = await this.achievements.unlockable(player.wallet.address, game);
      if (this.player !== player) return;
      for (const id of ids) this.emit({ type: "achievementUnlockable", id, ...game });
    } catch {
      // Eligibility notifications must not delay the result. Reloading the collection rechecks it.
      player.achievementChecks.delete(key);
    }
  }

  async loadAchievements(): Promise<void> {
    const player = this.player;
    const generation = this.generation;
    await this.configure();
    const games = player ? await Promise.all(Object.values(player.games).map(async (game) => ({
      mode: game.mode, gameId: (await game.currentId()).toString(),
    }))) : [];
    const items = await this.achievements.items(player?.wallet.address, games.filter(({ gameId }) => gameId !== "0"));
    if (this.generation !== generation) throw new InterfaceError("ERR_WALLET_CHANGED");
    this.emit({ type: "achievements", items });
  }

  async claimAchievement(id: number, gameId?: string, mode?: Mode): Promise<void> {
    const player = this.owner();
    const data = await this.achievements.claimData(player.wallet.address, id, gameId, mode);
    if (this.player !== player) throw new InterfaceError("ERR_WALLET_CHANGED");
    // Let the wallet estimate the mint against the current chain state.
    await player.wallet.send("claimAchievement", { to: this.addresses.achievements, data });
    if (this.player !== player) throw new InterfaceError("ERR_WALLET_CHANGED");
    await this.loadAchievements();
  }

  async loadLeaderboard(offset: number, limit: number, mode: Mode = "pvp", requestId = 0): Promise<void> {
    const player = this.player;
    const generation = this.generation;
    await this.configure();
    const block = await this.provider.getBlock("latest");
    if (!block) throw new InterfaceError("ERR_CHAIN");
    const page = await leaderboardPage(this.leaderboard, block.number, player?.wallet.address, offset, limit, mode);
    if (this.generation !== generation) throw new InterfaceError("ERR_WALLET_CHANGED");
    this.emit({ type: "leaderboard", requestId, mode, ...page });
  }
}
