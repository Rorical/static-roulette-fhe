// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {FHE, ebool, euint8, euint64} from "@fhevm/solidity/lib/FHE.sol";
import {StaticRouletteEscrow} from "./StaticRouletteEscrow.sol";
import {StaticRouletteGame} from "./StaticRouletteGame.sol";

/// @title Static Roulette Arena
/// @author Static Roulette contributors
/// @notice Matches two human owners for a tape duel at a public CHIP stake tier.
contract StaticRouletteArena is StaticRouletteGame, StaticRouletteEscrow {
    /// @notice Number of seconds to commit the next action.
    uint64 public constant TURN_TIMEOUT = 180;
    /// @notice The waiting public game per tier, or zero for an empty slot.
    mapping(uint8 tier => uint256 gameId) public waitingGameByTier;

    error InvalidTier();
    error AlreadyInGame();
    error GameNotWaiting();
    error NotGameOwner();
    error NotPrivateGame();
    error SharedSession();
    error TurnExpired();
    error TurnNotExpired();

    /// @notice A guest reserved the second seat and committed the deposit check.
    /// @param gameId The matched game.
    /// @param guest The guest's main wallet.
    /// @param session The guest's session key.
    event GameMatched(uint256 indexed gameId, address indexed guest, address session);
    /// @notice A waiting owner cancelled or a match failed its deposit check.
    /// @param gameId The cancelled game.
    /// @param failedDeposit Whether the deposit check failed.
    event GameCancelled(uint256 indexed gameId, bool failedDeposit);

    /// @notice Set the economy contracts.
    /// @param chipsAddress The CHIP token.
    /// @param leaderboardAddress The leaderboard.
    constructor(
        address chipsAddress,
        address leaderboardAddress
    ) StaticRouletteEscrow(chipsAddress, leaderboardAddress) {}

    /// @notice Join the public waiting game at this tier or open one.
    /// @param tier The public stake tier from zero to three.
    /// @param session The session key for this seat.
    /// @return gameId The opened or matched game.
    function enterQueue(uint8 tier, address session) external returns (uint256 gameId) {
        uint64 amount = _tierAmount(tier);
        _requireAvailable();
        gameId = waitingGameByTier[tier];
        if (gameId == 0) {
            gameId = _open(tier, session, amount, false);
            waitingGameByTier[tier] = gameId;
        } else {
            delete waitingGameByTier[tier];
            _join(gameId, session, amount);
        }
    }

    /// @notice Cancel a public or private waiting game and refund the owner.
    /// @param gameId The waiting game.
    function cancelQueue(uint256 gameId) external {
        GameView storage state = _games[gameId].state;
        if (state.status != Status.WAITING) revert GameNotWaiting();
        if (state.owner[0] != msg.sender) revert NotGameOwner();
        if (!state.privateGame) delete waitingGameByTier[state.tier];
        _cancel(gameId, state, false);
    }

    /// @notice Open an unlisted game. The first eligible wallet to join takes the guest seat.
    /// @param tier The public stake tier from zero to three.
    /// @param session The host's session key.
    /// @return gameId The new game ID used in the invitation.
    function createPrivate(uint8 tier, address session) external returns (uint256 gameId) {
        _requireAvailable();
        return _open(tier, session, _tierAmount(tier), true);
    }

    /// @notice Take the guest seat of an unlisted game.
    /// @param gameId The waiting private game.
    /// @param session The guest's session key.
    function joinPrivate(uint256 gameId, address session) external {
        _requireAvailable();
        GameView storage state = _games[gameId].state;
        if (state.status != Status.WAITING) revert GameNotWaiting();
        if (!state.privateGame) revert NotPrivateGame();
        _join(gameId, session, _tierAmount(state.tier));
    }

    /// @notice Award an expired turn to the other side.
    /// @param gameId The active game.
    function claimTimeout(uint256 gameId) external {
        Game storage game = _playingGame(gameId);
        GameView storage state = game.state;
        if (state.pending != Pending.NONE) revert OutcomeAlreadyPending();
        if (block.timestamp < state.deadline) revert TurnNotExpired();
        _finishGame(gameId, state, 1 - state.activeSide);
        _afterAction(gameId, game);
    }

    function _requireAvailable() private view {
        if (LEADERBOARD.pvpWriter() != address(this)) revert InvalidLeaderboardWriter();
        Status status = _games[currentGameOf[msg.sender]].state.status;
        if (status == Status.WAITING || status == Status.PLAYING) revert AlreadyInGame();
    }

    function _open(uint8 tier, address session, uint64 amount, bool privateGame) private returns (uint256 gameId) {
        gameId = ++_gameCount;
        GameView storage state = _games[gameId].state;
        _setSeat(state, 0, msg.sender, session);
        state.status = Status.WAITING;
        state.winner = NO_WINNER;
        state.tier = tier;
        state.privateGame = privateGame;
        currentGameOf[msg.sender] = gameId;
        _deposit(gameId, 0, msg.sender, FHE.asEuint64(amount));
        emit GameCreated(gameId, msg.sender, session);
    }

    function _join(uint256 gameId, address session, uint64 amount) private {
        GameView storage state = _games[gameId].state;
        if (state.session[0] == session) revert SharedSession();
        _setSeat(state, 1, msg.sender, session);
        state.status = Status.PLAYING;
        currentGameOf[msg.sender] = gameId;

        euint64 guestDeposit = _deposit(gameId, 1, msg.sender, FHE.asEuint64(amount));
        ebool hostOk = FHE.eq(_escrows[gameId].stakes[0], amount);
        ebool depositsOk = FHE.and(hostOk, FHE.eq(guestDeposit, amount));
        FHE.makePubliclyDecryptable(depositsOk);
        state.pendingDepositsOk = ebool.unwrap(depositsOk);
        _publish(gameId, state, Pending.START, euint8.wrap(0));
        emit GameMatched(gameId, msg.sender, session);
    }

    function _acceptStart(
        uint256 gameId,
        Game storage game,
        bytes calldata cleartexts
    ) internal override returns (bool) {
        (, bool depositsOk) = abi.decode(cleartexts, (uint64, bool));
        if (!depositsOk) _cancel(gameId, game.state, true);
        return depositsOk;
    }

    function _cancel(uint256 gameId, GameView storage state, bool matched) private {
        state.status = Status.CANCELLED;
        Escrow storage escrow = _escrows[gameId];
        _sendChips(state.owner[0], escrow.stakes[0]);
        if (matched) _sendChips(state.owner[1], escrow.stakes[1]);
        emit GameCancelled(gameId, matched);
    }

    function _checkTurn(GameView storage state) internal view override {
        if (block.timestamp >= state.deadline) revert TurnExpired();
    }

    function _afterAction(uint256 gameId, Game storage game) internal override {
        GameView storage state = game.state;
        if (state.status == Status.PLAYING && state.pending == Pending.NONE) {
            state.deadline = uint64(block.timestamp) + TURN_TIMEOUT;
            return;
        }
        state.deadline = 0;
        if (state.status == Status.FINISHED) {
            address winner = state.owner[state.winner];
            Escrow storage escrow = _escrows[gameId];
            _payWinner(gameId, winner, FHE.add(escrow.stakes[0], escrow.stakes[1]));
            LEADERBOARD.recordPvp(winner, state.owner[1 - state.winner]);
        }
    }

    function _tierAmount(uint8 tier) private pure returns (uint64) {
        if (tier > 3) revert InvalidTier();
        uint64[4] memory amounts = [uint64(0), 10 * 10 ** 6, 100 * 10 ** 6, 1_000 * 10 ** 6];
        return amounts[tier];
    }
}
