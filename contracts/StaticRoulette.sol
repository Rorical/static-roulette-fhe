// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {FHE, euint8, euint64, externalEuint64} from "@fhevm/solidity/lib/FHE.sol";
import {StaticRouletteEntity} from "./StaticRouletteEntity.sol";
import {StaticRouletteEscrow} from "./StaticRouletteEscrow.sol";

/// @title Static Roulette
/// @author Static Roulette contributors
/// @notice A one-player tape duel against an entity whose decisions use encrypted tape state.
contract StaticRoulette is StaticRouletteEntity, StaticRouletteEscrow {
    /// @notice Maximum deposit in CHIP base units.
    uint64 public constant MAX_STAKE = 1_000 * 10 ** 6;

    euint64 private _reservedPayout;

    error UnexpectedPreviousGame(uint256 expectedPrevious, uint256 currentGame);

    /// @notice A live duel was abandoned and its stake kept by the house.
    /// @param gameId The abandoned game.
    event GameAbandoned(uint256 indexed gameId);

    /// @notice Set the economy contracts.
    /// @param chipsAddress The CHIP token.
    /// @param leaderboardAddress The leaderboard.
    constructor(
        address chipsAddress,
        address leaderboardAddress
    ) StaticRouletteEscrow(chipsAddress, leaderboardAddress) {}

    /// @notice Commit a duel and abandon any live game belonging to the caller.
    /// @param stake The requested encrypted stake in CHIP base units.
    /// @param inputProof The stake input proof for this contract and main wallet.
    /// @param session The key authorized to play and read private tapes.
    /// @param expectedPrevious The owner’s latest game ID when they requested this start, or zero for a first game.
    /// @return gameId The newly committed game.
    function startGame(
        externalEuint64 stake,
        bytes calldata inputProof,
        address session,
        uint256 expectedPrevious
    ) external returns (uint256 gameId) {
        if (LEADERBOARD.pveWriter() != address(this)) revert InvalidLeaderboardWriter();

        uint256 previousId = currentGameOf[msg.sender];
        if (previousId != expectedPrevious) revert UnexpectedPreviousGame(expectedPrevious, previousId);
        GameView storage previous = _games[previousId].state;
        if (previous.status == Status.PLAYING) {
            previous.status = Status.ABANDONED;
            _clearPending(previous);
            emit GameAbandoned(previousId);
            _settleStake(previousId, msg.sender, false);
        }

        gameId = ++_gameCount;
        currentGameOf[msg.sender] = gameId;
        GameView storage state = _games[gameId].state;
        _setSeat(state, 0, msg.sender, session);
        state.status = Status.PLAYING;
        state.winner = NO_WINNER;
        _escrowStake(gameId, FHE.fromExternal(stake, inputProof));
        emit GameCreated(gameId, msg.sender, session);
        _publish(gameId, state, Pending.START, euint8.wrap(0));
    }

    /// @notice Progress an entity turn with no outcome pending.
    /// @param gameId The active game.
    function advanceEntity(uint256 gameId) external {
        Game storage game = _playingGame(gameId);
        if (game.state.pending != Pending.NONE) revert OutcomeAlreadyPending();
        if (game.state.activeSide != 1) revert WrongTurn();
        _actEntity(gameId, game, Rolls(0, 0), false, game.state.roundNumber);
    }

    function _escrowStake(uint256 gameId, euint64 requested) private {
        // The incoming deposit covers half of the new liability. Existing
        // reservations and the house half must fit within the current balance.
        euint64 available = FHE.sub(CHIPS.confidentialBalanceOf(address(this)), _reservedPayout);
        euint64 amount = FHE.min(FHE.min(requested, MAX_STAKE), available);
        euint64 actual = _deposit(gameId, 0, msg.sender, amount);
        _reservedPayout = FHE.allowThis(FHE.add(_reservedPayout, FHE.add(actual, actual)));
    }

    function _settleStake(uint256 gameId, address owner, bool won) private {
        euint64 stake = _escrows[gameId].stakes[0];
        euint64 liability = FHE.add(stake, stake);
        _reservedPayout = FHE.allowThis(FHE.sub(_reservedPayout, liability));
        if (won) _payWinner(gameId, owner, liability);
        LEADERBOARD.recordPve(owner, won);
    }

    function _afterAction(uint256 gameId, Game storage game) internal override {
        GameView storage state = game.state;
        if (state.status == Status.FINISHED) _settleStake(gameId, state.owner[0], state.winner == 0);
    }

    function _afterResolve(
        uint256 gameId,
        Game storage game,
        Rolls memory rolls,
        uint32 previousRound
    ) internal override {
        _actEntity(gameId, game, rolls, true, previousRound);
    }
}
