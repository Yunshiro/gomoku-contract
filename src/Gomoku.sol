// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

/// @title On-Chain Gomoku (五子棋)
/// @notice A fully on-chain PvP Gomoku game with wagering, timeout, and resignation.
/// @dev 15×15 board stored as uint8[225]. Win detection checks 4 directions from latest move.
contract Gomoku {
    // ──────────────────────────────────────
    //  Enums
    // ──────────────────────────────────────

    enum GameStatus {
        Waiting, // Created, waiting for opponent
        Playing, // Both players joined, game in progress
        Finished, // Game ended with a winner
        Cancelled, // Game cancelled before starting
        Draw // Board full, no winner
    }

    // ──────────────────────────────────────
    //  Structs
    // ──────────────────────────────────────

    struct Game {
        address player1; // Black stones (goes first)
        address player2; // White stones
        uint256 stake; // Wager per player (0 = friendly match)
        GameStatus status;
        address currentTurn; // Whose turn it is
        uint256 moveCount; // Number of moves made so far
        uint256 lastMoveTimestamp; // block.timestamp of the last move
        uint256 timeoutDuration; // Timeout period in seconds
        address winner; // Set when game ends with a winner
        uint256 createdAt; // block.timestamp when game was created
    }

    // ──────────────────────────────────────
    //  State
    // ──────────────────────────────────────

    uint256 public gameCounter;
    mapping(uint256 => Game) public games;
    mapping(uint256 => uint8[225]) private _boards;

    // Platform fee in basis points (e.g. 100 = 1%)
    uint256 public platformFeeBps;
    address public platformFeeRecipient;

    // Contract owner
    address public owner;

    // ──────────────────────────────────────
    //  Constants
    // ──────────────────────────────────────

    uint8 public constant BOARD_SIZE = 15;
    uint256 public constant TOTAL_CELLS = 225;
    uint256 public constant MIN_TIMEOUT = 30 seconds;
    uint256 public constant MAX_TIMEOUT = 30 minutes;
    uint256 public constant DEFAULT_TIMEOUT = 5 minutes;
    uint256 public constant MAX_FEE_BPS = 500; // 5% max

    // ──────────────────────────────────────
    //  Events
    // ──────────────────────────────────────

    event GameCreated(uint256 indexed gameId, address indexed player1, uint256 stake, uint256 timeoutDuration);
    event GameJoined(uint256 indexed gameId, address indexed player2);
    event GameCancelled(uint256 indexed gameId);
    event MoveMade(uint256 indexed gameId, address indexed player, uint8 x, uint8 y, uint256 moveNumber);
    event GameFinished(uint256 indexed gameId, address indexed winner, uint256 reward);
    event GameResigned(uint256 indexed gameId, address indexed resigner);
    event GameTimeout(uint256 indexed gameId, address indexed winner, address indexed timeoutPlayer);
    event GameDraw(uint256 indexed gameId);
    event PlatformFeeUpdated(uint256 oldFeeBps, uint256 newFeeBps);
    event OwnershipTransferred(address indexed oldOwner, address indexed newOwner);

    // ──────────────────────────────────────
    //  Errors
    // ──────────────────────────────────────

    error GameNotFound();
    error GameNotWaiting();
    error GameNotPlaying();
    error NotYourTurn();
    error PositionOutOfBounds();
    error PositionOccupied();
    error CannotJoinOwnGame();
    error IncorrectStake();
    error NotCreator();
    error NotPlayer();
    error NotTimedOut();
    error TimeoutDurationOutOfRange();
    error FeeOutOfRange();
    error NotOwner();
    error TransferFailed();
    error GameNotJoinable();
    error ZeroAddress();

    // ──────────────────────────────────────
    //  Modifiers
    // ──────────────────────────────────────

    modifier onlyOwner() {
        _checkOwner();
        _;
    }

    function _checkOwner() internal view {
        if (msg.sender != owner) revert NotOwner();
    }

    // ──────────────────────────────────────
    //  Constructor
    // ──────────────────────────────────────

    constructor(address _feeRecipient) {
        if (_feeRecipient == address(0)) revert ZeroAddress();
        owner = msg.sender;
        platformFeeRecipient = _feeRecipient;
        platformFeeBps = 100; // 1% default
    }

    // ──────────────────────────────────────
    //  Admin
    // ──────────────────────────────────────

    /// @notice Set the platform fee in basis points. Only callable by owner.
    /// @param _feeBps New fee in basis points (max 500 = 5%).
    function setPlatformFee(uint256 _feeBps) external onlyOwner {
        if (_feeBps > MAX_FEE_BPS) revert FeeOutOfRange();
        uint256 oldFee = platformFeeBps;
        platformFeeBps = _feeBps;
        emit PlatformFeeUpdated(oldFee, _feeBps);
    }

    /// @notice Set the platform fee recipient. Only callable by owner.
    function setFeeRecipient(address _feeRecipient) external onlyOwner {
        if (_feeRecipient == address(0)) revert ZeroAddress();
        platformFeeRecipient = _feeRecipient;
    }

    /// @notice Transfer contract ownership.
    function transferOwnership(address _newOwner) external onlyOwner {
        if (_newOwner == address(0)) revert ZeroAddress();
        address oldOwner = owner;
        owner = _newOwner;
        emit OwnershipTransferred(oldOwner, _newOwner);
    }

    // ──────────────────────────────────────
    //  Game Lifecycle
    // ──────────────────────────────────────

    /// @notice Create a new game room. msg.value is the stake per player.
    /// @param _timeoutDuration Timeout in seconds (0 = use default 5 min).
    /// @return gameId The ID of the newly created game.
    function createGame(uint256 _timeoutDuration) external payable returns (uint256 gameId) {
        if (_timeoutDuration == 0) {
            _timeoutDuration = DEFAULT_TIMEOUT;
        } else if (_timeoutDuration < MIN_TIMEOUT || _timeoutDuration > MAX_TIMEOUT) {
            revert TimeoutDurationOutOfRange();
        }

        gameId = ++gameCounter;

        games[gameId] = Game({
            player1: msg.sender,
            player2: address(0),
            stake: msg.value,
            status: GameStatus.Waiting,
            currentTurn: address(0),
            moveCount: 0,
            lastMoveTimestamp: 0,
            timeoutDuration: _timeoutDuration,
            winner: address(0),
            createdAt: block.timestamp
        });

        emit GameCreated(gameId, msg.sender, msg.value, _timeoutDuration);
    }

    /// @notice Join an existing game as player 2 (white).
    /// @param _gameId The game to join.
    function joinGame(uint256 _gameId) external payable {
        Game storage game = games[_gameId];
        if (game.player1 == address(0)) revert GameNotFound();
        if (game.status != GameStatus.Waiting) revert GameNotJoinable();
        if (msg.sender == game.player1) revert CannotJoinOwnGame();
        if (msg.value != game.stake) revert IncorrectStake();

        game.player2 = msg.sender;
        game.status = GameStatus.Playing;
        game.currentTurn = game.player1; // Black goes first
        game.lastMoveTimestamp = block.timestamp;

        emit GameJoined(_gameId, msg.sender);
    }

    /// @notice Cancel a game that hasn't been joined yet.
    /// @param _gameId The game to cancel.
    function cancelGame(uint256 _gameId) external {
        Game storage game = games[_gameId];
        if (game.player1 == address(0)) revert GameNotFound();
        if (game.status != GameStatus.Waiting) revert GameNotWaiting();
        if (msg.sender != game.player1) revert NotCreator();

        game.status = GameStatus.Cancelled;

        emit GameCancelled(_gameId);

        // Return stake to creator (CEI: state change + event before transfer)
        (bool ok,) = game.player1.call{value: game.stake}("");
        if (!ok) revert TransferFailed();
    }

    // ──────────────────────────────────────
    //  Gameplay
    // ──────────────────────────────────────

    /// @notice Place a stone on the board.
    /// @param _gameId The game ID.
    /// @param x X coordinate (0-14, left to right).
    /// @param y Y coordinate (0-14, top to bottom).
    function makeMove(uint256 _gameId, uint8 x, uint8 y) external {
        Game storage game = games[_gameId];
        if (game.status != GameStatus.Playing) revert GameNotPlaying();
        if (msg.sender != game.currentTurn) revert NotYourTurn();
        if (x >= BOARD_SIZE || y >= BOARD_SIZE) revert PositionOutOfBounds();

        uint8[225] storage board = _boards[_gameId];
        uint256 idx = uint256(y) * 15 + uint256(x);
        if (board[idx] != 0) revert PositionOccupied();

        // Determine stone color: 1 = black (player1), 2 = white (player2)
        uint8 stone = msg.sender == game.player1 ? uint8(1) : uint8(2);
        board[idx] = stone;

        game.moveCount++;
        game.lastMoveTimestamp = block.timestamp;

        emit MoveMade(_gameId, msg.sender, x, y, game.moveCount);

        // Check for win
        if (_checkWin(_gameId, x, y, stone)) {
            game.status = GameStatus.Finished;
            game.winner = msg.sender;
            _settleGame(_gameId, msg.sender);
            return;
        }

        // Check for draw (board full)
        if (game.moveCount >= TOTAL_CELLS) {
            game.status = GameStatus.Draw;
            _refundDraw(_gameId);
            return;
        }

        // Switch turn
        game.currentTurn = msg.sender == game.player1 ? game.player2 : game.player1;
    }

    /// @notice Claim victory because the opponent has timed out.
    /// @param _gameId The game ID.
    function claimTimeout(uint256 _gameId) external {
        Game storage game = games[_gameId];
        if (game.status != GameStatus.Playing) revert GameNotPlaying();
        if (msg.sender != game.player1 && msg.sender != game.player2) {
            revert NotPlayer();
        }
        // Minor validator timestamp drift is acceptable for the 30–1800 second game timeout window.
        // forge-lint: disable-next-line(block-timestamp)
        if (block.timestamp < game.lastMoveTimestamp + game.timeoutDuration) {
            revert NotTimedOut();
        }

        // The opponent (current turn player) has timed out
        address opponent = game.currentTurn;
        if (msg.sender == opponent) revert NotTimedOut(); // Can't call timeout on yourself

        game.status = GameStatus.Finished;
        game.winner = msg.sender;

        emit GameTimeout(_gameId, msg.sender, opponent);
        _settleGame(_gameId, msg.sender);
    }

    /// @notice Resign from the game. The opponent wins.
    /// @param _gameId The game ID.
    function resign(uint256 _gameId) external {
        Game storage game = games[_gameId];
        if (game.status != GameStatus.Playing) revert GameNotPlaying();
        if (msg.sender != game.player1 && msg.sender != game.player2) {
            revert NotPlayer();
        }

        address opponent = msg.sender == game.player1 ? game.player2 : game.player1;

        game.status = GameStatus.Finished;
        game.winner = opponent;

        emit GameResigned(_gameId, msg.sender);
        _settleGame(_gameId, opponent);
    }

    // ──────────────────────────────────────
    //  View / Read Functions
    // ──────────────────────────────────────

    /// @notice Get the full board state for a game.
    /// @param _gameId The game ID.
    /// @return A flat array of 225 uint8 values (0=empty, 1=black, 2=white),
    ///         indexed by y * 15 + x.
    function getBoard(uint256 _gameId) external view returns (uint8[225] memory) {
        return _boards[_gameId];
    }

    /// @notice Get the stone at a specific position.
    /// @param _gameId The game ID.
    /// @param x X coordinate (0-14).
    /// @param y Y coordinate (0-14).
    function getCell(uint256 _gameId, uint8 x, uint8 y) external view returns (uint8) {
        if (x >= BOARD_SIZE || y >= BOARD_SIZE) revert PositionOutOfBounds();
        return _boards[_gameId][uint256(y) * 15 + uint256(x)];
    }

    /// @notice Get a compact summary of a game (useful for lobby listing).
    function getGameSummary(uint256 _gameId)
        external
        view
        returns (
            address player1,
            address player2,
            uint256 stake,
            GameStatus status,
            address currentTurn,
            uint256 moveCount,
            address winner,
            uint256 lastMoveTimestamp,
            uint256 timeoutDuration
        )
    {
        Game storage game = games[_gameId];
        player1 = game.player1;
        player2 = game.player2;
        stake = game.stake;
        status = game.status;
        currentTurn = game.currentTurn;
        moveCount = game.moveCount;
        winner = game.winner;
        lastMoveTimestamp = game.lastMoveTimestamp;
        timeoutDuration = game.timeoutDuration;
    }

    // ──────────────────────────────────────
    //  Internal: Win Detection
    // ──────────────────────────────────────

    /// @notice Check if placing stone at (x, y) results in 5 in a row.
    function _checkWin(uint256 _gameId, uint8 x, uint8 y, uint8 stone) private view returns (bool) {
        // Four directions: horizontal, vertical, diagonal (\), anti-diagonal (/)
        // We only need to check from the latest move.

        if (_countLine(_gameId, x, y, stone, 1, 0) >= 5) return true; // horizontal
        if (_countLine(_gameId, x, y, stone, 0, 1) >= 5) return true; // vertical
        if (_countLine(_gameId, x, y, stone, 1, 1) >= 5) return true; // diagonal \
        if (_countLine(_gameId, x, y, stone, 1, -1) >= 5) return true; // anti-diagonal /

        return false;
    }

    /// @notice Count consecutive stones of `stone` along a line through (x, y).
    function _countLine(uint256 _gameId, uint8 x, uint8 y, uint8 stone, int8 dx, int8 dy) private view returns (uint8) {
        uint8 count = 1; // The stone at (x, y) itself
        count += _countDirection(_gameId, x, y, stone, dx, dy);
        count += _countDirection(_gameId, x, y, stone, -dx, -dy);
        return count;
    }

    /// @notice Count consecutive stones in one direction from (x, y), excluding (x, y).
    function _countDirection(uint256 _gameId, uint8 x, uint8 y, uint8 stone, int8 dx, int8 dy)
        private
        view
        returns (uint8)
    {
        uint8[225] storage board = _boards[_gameId];
        uint8 count = 0;
        int256 curX = int256(uint256(x)) + dx;
        int256 curY = int256(uint256(y)) + dy;

        while (curX >= 0 && curX < 15 && curY >= 0 && curY < 15) {
            // The loop condition proves both coordinates are non-negative and less than 15.
            // forge-lint: disable-next-line(unsafe-typecast)
            if (board[uint256(curY) * 15 + uint256(curX)] != stone) break;
            count++;
            if (count >= 4) break;
            curX += dx;
            curY += dy;
        }
        return count;
    }

    // ──────────────────────────────────────
    //  Internal: Settlement
    // ──────────────────────────────────────

    /// @notice Pay out the winner. Applies platform fee on the total pool.
    /// @dev Uses checks-effects-interactions: call only after state updates.
    function _settleGame(uint256 _gameId, address _winner) private {
        Game storage game = games[_gameId];
        uint256 totalPool = game.stake * 2;

        uint256 fee = 0;
        if (platformFeeBps > 0 && totalPool > 0 && platformFeeRecipient != address(0)) {
            fee = (totalPool * platformFeeBps) / 10000;
        }

        uint256 reward = totalPool - fee;

        emit GameFinished(_gameId, _winner, reward);

        // CEI: emit event before external calls
        if (fee > 0) {
            (bool feeOk,) = platformFeeRecipient.call{value: fee}("");
            if (!feeOk) revert TransferFailed();
        }

        if (reward > 0) {
            (bool ok,) = _winner.call{value: reward}("");
            if (!ok) revert TransferFailed();
        }
    }

    /// @notice Refund both players on a draw.
    function _refundDraw(uint256 _gameId) private {
        Game storage game = games[_gameId];
        uint256 stake = game.stake;

        emit GameDraw(_gameId);

        if (stake > 0) {
            (bool ok1,) = game.player1.call{value: stake}("");
            if (!ok1) revert TransferFailed();
            (bool ok2,) = game.player2.call{value: stake}("");
            if (!ok2) revert TransferFailed();
        }
    }
}
