// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {FHE, ebool, euint64} from "@fhevm/solidity/lib/FHE.sol";
import {StaticRoulette} from "../StaticRoulette.sol";

/// @title Static Roulette fixture
/// @author Static Roulette contributors
/// @notice Loads controlled states for the mock coprocessor tests.
/// @dev The deploy script deploys StaticRoulette directly.
contract StaticRouletteHarness is StaticRoulette {
    constructor(address chipsAddress, address leaderboardAddress) StaticRoulette(chipsAddress, leaderboardAddress) {}

    struct Position {
        bool[] tapes;
        Item[][2] items;
        uint8 activeSide;
        uint8[2] sanity;
        uint8[2] knownMask;
        bool[2] jammed;
        bool amplified;
        bool overloaded;
    }

    /// @notice Install a game position with uniquely encrypted tapes.
    /// @param position The position to install.
    function configure(Position calldata position) external {
        _configure(_fixture(), position);
    }

    /// @notice Install a controlled position after exercising the real stake commitment.
    /// @param position The position to install.
    function configureStaked(Position calldata position) external {
        Game storage game = _playingGame(currentGameOf[msg.sender]);
        _clearPending(game.state);
        _configure(game, position);
    }

    function _configure(Game storage game, Position calldata position) private {
        GameView storage state = game.state;
        state.roundNumber = 1;
        state.activeSide = position.activeSide;
        state.sanity = position.sanity;
        state.knownMask = position.knownMask;
        state.jammed = position.jammed;
        state.amplified = position.amplified;
        state.overloaded = position.overloaded;
        state.tapeCount = uint8(position.tapes.length);
        for (uint8 side; side < 2; ++side) {
            for (uint256 index; index < position.items[side].length; ++index) {
                state.items[side].push(position.items[side][index]);
            }
        }
        for (uint8 index; index < state.tapeCount; ++index) {
            // Unique ciphertexts keep permission fixtures representative of actual deals.
            ebool clean = FHE.lt(FHE.randEuint8(), 0);
            if (position.tapes[index]) ++state.contaminatedCount;
            ebool contaminated = FHE.allowThis(position.tapes[index] ? FHE.not(clean) : clean);
            game.tapes[index].contaminated = contaminated;
            if ((state.knownMask[0] & _bit(index)) != 0) FHE.allow(contaminated, state.session[0]);
        }
    }

    /// @notice Exercise the production round sampler at the maximum tape count.
    function dealEight() external {
        Game storage game = _fixture();
        game.state.sanity = [MAX_SANITY, MAX_SANITY];
        _loadRound(_gameCount, game, 8, Rolls(0, 0));
    }

    uint64 private _fixtureSeed;
    bool private _useFixtureSeed;

    /// @notice Set a seed for the next commitment in a deterministic rules fixture.
    /// @param seed The test seed.
    function setNextSeed(uint64 seed) external {
        _fixtureSeed = seed;
        _useFixtureSeed = true;
    }

    uint64 private _simulationSeed;
    uint256 private _simulationCounter;

    /// @notice Seed the public rolls for a sequence of full mock games.
    /// @param seed The simulation seed.
    function seedSimulation(uint64 seed) external {
        _simulationSeed = seed;
        _simulationCounter = 1;
    }

    function _newSeed() internal override returns (euint64) {
        if (_useFixtureSeed) {
            _useFixtureSeed = false;
            return FHE.asEuint64(_fixtureSeed);
        }
        if (_simulationCounter != 0) {
            return FHE.asEuint64(uint64(uint256(keccak256(abi.encode(_simulationSeed, _simulationCounter++)))));
        }
        return super._newSeed();
    }

    function _fixture() private returns (Game storage game) {
        uint256 gameId = ++_gameCount;
        currentGameOf[msg.sender] = gameId;
        game = _games[gameId];
        _setSeat(game.state, 0, msg.sender, msg.sender);
        game.state.status = Status.PLAYING;
        game.state.winner = NO_WINNER;
        _escrows[gameId].stakes[0] = FHE.allowThis(FHE.asEuint64(0));
    }
}
