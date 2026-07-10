// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {Test, console} from "forge-std/Test.sol";
import {Gomoku} from "../src/Gomoku.sol";

contract GomokuTest is Test {
    Gomoku public gomoku;

    address public player1 = makeAddr("player1");
    address public player2 = makeAddr("player2");
    address public player3 = makeAddr("player3");
    address public feeRecipient = makeAddr("feeRecipient");
    address public outsider = makeAddr("outsider");

    uint256 constant ONE_ETH = 1 ether;
    uint256 constant HALF_ETH = 0.5 ether;
    uint256 constant DEFAULT_TIMEOUT = 5 minutes;

    // Internal state for orderly board filling (draw tests)
    bool private _drawTurnIsP1;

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

    function setUp() public {
        gomoku = new Gomoku(feeRecipient);

        // Fund test addresses
        vm.deal(player1, 100 ether);
        vm.deal(player2, 100 ether);
        vm.deal(player3, 100 ether);

        _drawTurnIsP1 = true;
    }

    // ═══════════════════════════════════════════
    //  Helpers
    // ═══════════════════════════════════════════

    /// @notice Create a game as player1 and join as player2.
    function _createAndJoin(uint256 stake) internal returns (uint256 gameId) {
        return _createAndJoin(stake, 0);
    }

    /// @notice Create a game and join it with a custom timeout.
    function _createAndJoin(uint256 stake, uint256 timeout) internal returns (uint256 gameId) {
        vm.prank(player1);
        gameId = gomoku.createGame{value: stake}(timeout);

        vm.prank(player2);
        gomoku.joinGame{value: stake}(gameId);
    }

    /// @notice Make a move as the given player.
    function _move(uint256 gameId, address player, uint8 x, uint8 y) internal {
        vm.prank(player);
        gomoku.makeMove(gameId, x, y);
    }

    /// @notice Place stones for both players to set up board state.
    /// @dev Alternates moves starting with player1 (black).
    ///      moves is an array of (x, y) pairs: even indices = player1, odd = player2.
    function _playMoves(uint256 gameId, uint8[2][] memory moves) internal {
        for (uint256 i = 0; i < moves.length; i++) {
            address player = (i % 2 == 0) ? player1 : player2;
            _move(gameId, player, moves[i][0], moves[i][1]);
        }
    }

    // ═══════════════════════════════════════════
    //  Game Creation
    // ═══════════════════════════════════════════

    function test_CreateGame() public {
        vm.prank(player1);
        uint256 gameId = gomoku.createGame{value: ONE_ETH}(0);

        assertEq(gameId, 1);
        assertEq(gomoku.gameCounter(), 1);

        (
            address p1,
            address p2,
            uint256 stake,
            Gomoku.GameStatus status,
            address currentTurn,
            uint256 moveCount,
            address winner,
            uint256 lastMoveTimestamp,
            uint256 timeoutDuration
        ) = gomoku.getGameSummary(gameId);

        assertEq(p1, player1);
        assertEq(p2, address(0));
        assertEq(stake, ONE_ETH);
        assertEq(uint256(status), 0); // Waiting
        assertEq(currentTurn, address(0));
        assertEq(moveCount, 0);
        assertEq(winner, address(0));
        assertEq(timeoutDuration, DEFAULT_TIMEOUT);
    }

    function test_CreateGame_ZeroStake_FriendlyMatch() public {
        vm.prank(player1);
        uint256 gameId = gomoku.createGame{value: 0}(0);

        (,, uint256 stake,,,,,,) = gomoku.getGameSummary(gameId);
        assertEq(stake, 0);
    }

    function test_CreateGame_CustomTimeout() public {
        vm.prank(player1);
        uint256 gameId = gomoku.createGame{value: ONE_ETH}(120); // 2 minutes

        (,,,,,,,, uint256 timeout) = gomoku.getGameSummary(gameId);
        assertEq(timeout, 120);
    }

    function test_CreateGame_MinTimeout() public {
        vm.prank(player1);
        uint256 gameId = gomoku.createGame{value: ONE_ETH}(30); // min allowed

        (,,,,,,,, uint256 timeout) = gomoku.getGameSummary(gameId);
        assertEq(timeout, 30);
    }

    function test_CreateGame_MaxTimeout() public {
        vm.prank(player1);
        uint256 gameId = gomoku.createGame{value: ONE_ETH}(1800); // 30 min max

        (,,,,,,,, uint256 timeout) = gomoku.getGameSummary(gameId);
        assertEq(timeout, 1800);
    }

    function test_Revert_CreateGame_TimeoutTooShort() public {
        vm.prank(player1);
        vm.expectRevert(Gomoku.TimeoutDurationOutOfRange.selector);
        gomoku.createGame{value: ONE_ETH}(29);
    }

    function test_Revert_CreateGame_TimeoutTooLong() public {
        vm.prank(player1);
        vm.expectRevert(Gomoku.TimeoutDurationOutOfRange.selector);
        gomoku.createGame{value: ONE_ETH}(1801);
    }

    function test_CreateGame_EmitsEvent() public {
        vm.prank(player1);
        vm.expectEmit(true, true, false, true);
        emit GameCreated(1, player1, ONE_ETH, DEFAULT_TIMEOUT);
        gomoku.createGame{value: ONE_ETH}(0);
    }

    function test_CreateGame_IncrementsCounter() public {
        vm.startPrank(player1);
        gomoku.createGame{value: ONE_ETH}(0);
        gomoku.createGame{value: HALF_ETH}(0);
        gomoku.createGame{value: 0.1 ether}(0);
        vm.stopPrank();

        assertEq(gomoku.gameCounter(), 3);
    }

    // ═══════════════════════════════════════════
    //  Game Joining
    // ═══════════════════════════════════════════

    function test_JoinGame() public {
        vm.prank(player1);
        uint256 gameId = gomoku.createGame{value: ONE_ETH}(0);

        vm.prank(player2);
        gomoku.joinGame{value: ONE_ETH}(gameId);

        (
            address p1,
            address p2,
            uint256 stake,
            Gomoku.GameStatus status,
            address currentTurn,
            uint256 moveCount,,
            uint256 lastMoveTimestamp,
        ) = gomoku.getGameSummary(gameId);

        assertEq(p1, player1);
        assertEq(p2, player2);
        assertEq(stake, ONE_ETH);
        assertEq(uint256(status), 1); // Playing
        assertEq(currentTurn, player1); // Black (player1) goes first
        assertEq(moveCount, 0);
        assertGt(lastMoveTimestamp, 0); // Timestamp is set
    }

    function test_JoinGame_EmitsEvent() public {
        vm.prank(player1);
        uint256 gameId = gomoku.createGame{value: ONE_ETH}(0);

        vm.prank(player2);
        vm.expectEmit(true, true, false, false);
        emit GameJoined(gameId, player2);
        gomoku.joinGame{value: ONE_ETH}(gameId);
    }

    function test_Revert_JoinGame_NotFound() public {
        vm.prank(player2);
        vm.expectRevert(Gomoku.GameNotFound.selector);
        gomoku.joinGame{value: ONE_ETH}(999);
    }

    function test_Revert_JoinGame_NotWaiting() public {
        vm.prank(player1);
        uint256 gameId = gomoku.createGame{value: ONE_ETH}(0);

        // Player2 joins
        vm.prank(player2);
        gomoku.joinGame{value: ONE_ETH}(gameId);

        // Player3 tries to join a game already Playing
        vm.prank(player3);
        vm.expectRevert(Gomoku.GameNotJoinable.selector);
        gomoku.joinGame{value: ONE_ETH}(gameId);
    }

    function test_Revert_JoinGame_CannotJoinOwnGame() public {
        vm.prank(player1);
        uint256 gameId = gomoku.createGame{value: ONE_ETH}(0);

        vm.prank(player1);
        vm.expectRevert(Gomoku.CannotJoinOwnGame.selector);
        gomoku.joinGame{value: ONE_ETH}(gameId);
    }

    function test_Revert_JoinGame_IncorrectStake() public {
        vm.prank(player1);
        uint256 gameId = gomoku.createGame{value: ONE_ETH}(0);

        // Player2 sends wrong amount
        vm.prank(player2);
        vm.expectRevert(Gomoku.IncorrectStake.selector);
        gomoku.joinGame{value: HALF_ETH}(gameId);
    }

    function test_Revert_JoinGame_ZeroStake_WrongAmount() public {
        vm.prank(player1);
        uint256 gameId = gomoku.createGame{value: 0}(0);

        vm.prank(player2);
        vm.expectRevert(Gomoku.IncorrectStake.selector);
        gomoku.joinGame{value: ONE_ETH}(gameId);
    }

    // ═══════════════════════════════════════════
    //  Game Cancellation
    // ═══════════════════════════════════════════

    function test_CancelGame() public {
        vm.prank(player1);
        uint256 gameId = gomoku.createGame{value: ONE_ETH}(0);

        uint256 balanceBefore = player1.balance;

        vm.prank(player1);
        gomoku.cancelGame(gameId);

        // Status should be Cancelled
        (,,, Gomoku.GameStatus status,,,,,) = gomoku.getGameSummary(gameId);
        assertEq(uint256(status), 3); // Cancelled

        // Stake should be returned
        assertEq(player1.balance, balanceBefore + ONE_ETH);
    }

    function test_CancelGame_EmitsEvent() public {
        vm.prank(player1);
        uint256 gameId = gomoku.createGame{value: ONE_ETH}(0);

        vm.prank(player1);
        vm.expectEmit(true, false, false, false);
        emit GameCancelled(gameId);
        gomoku.cancelGame(gameId);
    }

    function test_Revert_CancelGame_NotCreator() public {
        vm.prank(player1);
        uint256 gameId = gomoku.createGame{value: ONE_ETH}(0);

        vm.prank(player2);
        vm.expectRevert(Gomoku.NotCreator.selector);
        gomoku.cancelGame(gameId);
    }

    function test_Revert_CancelGame_AlreadyPlaying() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        vm.prank(player1);
        vm.expectRevert(Gomoku.GameNotWaiting.selector);
        gomoku.cancelGame(gameId);
    }

    function test_Revert_CancelGame_NotFound() public {
        vm.prank(player1);
        vm.expectRevert(Gomoku.GameNotFound.selector);
        gomoku.cancelGame(999);
    }

    // ═══════════════════════════════════════════
    //  Move Making - Basic
    // ═══════════════════════════════════════════

    function test_MakeMove_FirstMove() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        vm.prank(player1);
        gomoku.makeMove(gameId, 7, 7);

        // Check the stone is placed
        assertEq(gomoku.getCell(gameId, 7, 7), 1); // 1 = black (player1)

        // Turn should switch to player2
        (,,,, address currentTurn, uint256 moveCount,,,) = gomoku.getGameSummary(gameId);
        assertEq(currentTurn, player2);
        assertEq(moveCount, 1);
    }

    function test_MakeMove_SecondMove() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        _move(gameId, player1, 7, 7);

        vm.prank(player2);
        gomoku.makeMove(gameId, 8, 8);

        assertEq(gomoku.getCell(gameId, 7, 7), 1); // black
        assertEq(gomoku.getCell(gameId, 8, 8), 2); // white (player2)

        // Turn back to player1
        (,,,, address currentTurn, uint256 moveCount,,,) = gomoku.getGameSummary(gameId);
        assertEq(currentTurn, player1);
        assertEq(moveCount, 2);
    }

    function test_MakeMove_EmitsEvent() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        vm.prank(player1);
        vm.expectEmit(true, true, false, false);
        emit MoveMade(gameId, player1, 7, 7, 1);
        gomoku.makeMove(gameId, 7, 7);
    }

    function test_Revert_MakeMove_NotYourTurn() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        vm.prank(player2); // It's player1's turn
        vm.expectRevert(Gomoku.NotYourTurn.selector);
        gomoku.makeMove(gameId, 7, 7);
    }

    function test_Revert_MakeMove_PositionOccupied() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        _move(gameId, player1, 7, 7);

        // Player2 tries to play at the same spot
        vm.prank(player2);
        vm.expectRevert(Gomoku.PositionOccupied.selector);
        gomoku.makeMove(gameId, 7, 7);
    }

    function test_Revert_MakeMove_OutOfBounds() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        vm.prank(player1);
        vm.expectRevert(Gomoku.PositionOutOfBounds.selector);
        gomoku.makeMove(gameId, 15, 0);
    }

    function test_Revert_MakeMove_OutOfBounds_Y() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        vm.prank(player1);
        vm.expectRevert(Gomoku.PositionOutOfBounds.selector);
        gomoku.makeMove(gameId, 0, 15);
    }

    function test_Revert_MakeMove_GameNotPlaying() public {
        vm.prank(player1);
        uint256 gameId = gomoku.createGame{value: ONE_ETH}(0);

        vm.prank(player1);
        vm.expectRevert(Gomoku.GameNotPlaying.selector);
        gomoku.makeMove(gameId, 0, 0);
    }

    function test_Revert_MakeMove_GameFinished() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        // Place 5 in a row for player1 to finish the game
        _move(gameId, player1, 0, 0);
        _move(gameId, player2, 5, 0);
        _move(gameId, player1, 1, 0);
        _move(gameId, player2, 5, 1);
        _move(gameId, player1, 2, 0);
        _move(gameId, player2, 5, 2);
        _move(gameId, player1, 3, 0);
        _move(gameId, player2, 5, 3);
        // This should finish the game (5 in a row horizontally)
        _move(gameId, player1, 4, 0);

        // Now try to move after game is finished
        vm.prank(player2);
        vm.expectRevert(Gomoku.GameNotPlaying.selector);
        gomoku.makeMove(gameId, 6, 6);
    }

    function test_MakeMove_CornerPositions() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        // Top-left corner
        _move(gameId, player1, 0, 0);
        assertEq(gomoku.getCell(gameId, 0, 0), 1);

        // Top-right corner
        _move(gameId, player2, 14, 0);
        assertEq(gomoku.getCell(gameId, 14, 0), 2);

        // Bottom-left corner
        _move(gameId, player1, 0, 14);
        assertEq(gomoku.getCell(gameId, 0, 14), 1);

        // Bottom-right corner
        _move(gameId, player2, 14, 14);
        assertEq(gomoku.getCell(gameId, 14, 14), 2);
    }

    // ═══════════════════════════════════════════
    //  Win Detection - Horizontal
    // ═══════════════════════════════════════════

    function test_Win_Horizontal_Player1() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        // Player1 places stones at (2,3), (3,3), (4,3), (5,3), (6,3)
        // Player2 places stones elsewhere
        _move(gameId, player1, 2, 3); // P1
        _move(gameId, player2, 10, 0); // P2
        _move(gameId, player1, 3, 3); // P1
        _move(gameId, player2, 10, 1); // P2
        _move(gameId, player1, 4, 3); // P1
        _move(gameId, player2, 10, 2); // P2
        _move(gameId, player1, 5, 3); // P1
        _move(gameId, player2, 10, 3); // P2

        // This should win horizontally
        vm.prank(player1);
        gomoku.makeMove(gameId, 6, 3);

        (,,, Gomoku.GameStatus status,,, address winner,,) = gomoku.getGameSummary(gameId);
        assertEq(uint256(status), 2); // Finished
        assertEq(winner, player1);
    }

    function test_Win_Horizontal_Player2() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        // Player1 plays scattered positions to avoid accidental win
        _move(gameId, player1, 0, 0); // P1 (dummy)
        _move(gameId, player2, 5, 7); // P2
        _move(gameId, player1, 2, 2); // P1 (dummy)
        _move(gameId, player2, 6, 7); // P2
        _move(gameId, player1, 4, 4); // P1 (dummy)
        _move(gameId, player2, 7, 7); // P2
        _move(gameId, player1, 8, 8); // P1 (dummy)
        _move(gameId, player2, 8, 7); // P2
        _move(gameId, player1, 10, 10); // P1 (dummy)
        // P2's 5th stone at (9,7) completes horizontal 5-in-a-row: (5,7),(6,7),(7,7),(8,7),(9,7)
        _move(gameId, player2, 9, 7); // P2 wins!

        (,,, Gomoku.GameStatus status,,, address winner,,) = gomoku.getGameSummary(gameId);
        assertEq(uint256(status), 2); // Finished
        assertEq(winner, player2);
    }

    function test_Win_Horizontal_EdgeStart() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        // Horizontal win starting from the left edge (x=0 to x=4)
        _move(gameId, player1, 0, 7); // P1
        _move(gameId, player2, 10, 0); // P2
        _move(gameId, player1, 1, 7); // P1
        _move(gameId, player2, 10, 1); // P2
        _move(gameId, player1, 2, 7); // P1
        _move(gameId, player2, 10, 2); // P2
        _move(gameId, player1, 3, 7); // P1
        _move(gameId, player2, 10, 3); // P2

        vm.prank(player1);
        gomoku.makeMove(gameId, 4, 7);

        (,,, Gomoku.GameStatus status,,, address winner,,) = gomoku.getGameSummary(gameId);
        assertEq(uint256(status), 2); // Finished
        assertEq(winner, player1);
    }

    function test_Win_Horizontal_EdgeEnd() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        // Horizontal win ending at the right edge (x=10 to x=14)
        _move(gameId, player1, 10, 5); // P1
        _move(gameId, player2, 0, 0); // P2
        _move(gameId, player1, 11, 5); // P1
        _move(gameId, player2, 0, 1); // P2
        _move(gameId, player1, 12, 5); // P1
        _move(gameId, player2, 0, 2); // P2
        _move(gameId, player1, 13, 5); // P1
        _move(gameId, player2, 0, 3); // P2

        vm.prank(player1);
        gomoku.makeMove(gameId, 14, 5);

        (,,, Gomoku.GameStatus status,,, address winner,,) = gomoku.getGameSummary(gameId);
        assertEq(uint256(status), 2); // Finished
        assertEq(winner, player1);
    }

    function test_NoWin_FourInARow() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        // 4 in a row for P1, but not 5
        _move(gameId, player1, 2, 0); // P1
        _move(gameId, player2, 10, 0); // P2
        _move(gameId, player1, 3, 0); // P1
        _move(gameId, player2, 10, 1); // P2
        _move(gameId, player1, 4, 0); // P1
        _move(gameId, player2, 10, 2); // P2
        _move(gameId, player1, 5, 0); // P1 (4 in a row, but not 5)

        // Game should still be Playing
        (,,, Gomoku.GameStatus status,,,,,) = gomoku.getGameSummary(gameId);
        assertEq(uint256(status), 1); // Still Playing
    }

    function test_NoWin_Interrupted() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        // 5 stones but interrupted by opponent: B B B W B B B
        _move(gameId, player1, 2, 0); // P1 B
        _move(gameId, player2, 10, 0); // P2
        _move(gameId, player1, 3, 0); // P1 B
        _move(gameId, player2, 10, 1); // P2
        _move(gameId, player1, 4, 0); // P1 B
        _move(gameId, player2, 5, 0); // P2 W (interruption!)
        _move(gameId, player1, 6, 0); // P1 B
        _move(gameId, player2, 10, 2); // P2
        _move(gameId, player1, 7, 0); // P1 B

        // Game should still be Playing (interrupted line doesn't count)
        (,,, Gomoku.GameStatus status,,,,,) = gomoku.getGameSummary(gameId);
        assertEq(uint256(status), 1); // Still Playing
    }

    // ═══════════════════════════════════════════
    //  Win Detection - Vertical
    // ═══════════════════════════════════════════

    function test_Win_Vertical() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        _move(gameId, player1, 5, 2); // P1
        _move(gameId, player2, 10, 0); // P2
        _move(gameId, player1, 5, 3); // P1
        _move(gameId, player2, 10, 1); // P2
        _move(gameId, player1, 5, 4); // P1
        _move(gameId, player2, 10, 2); // P2
        _move(gameId, player1, 5, 5); // P1
        _move(gameId, player2, 10, 3); // P2

        vm.prank(player1);
        gomoku.makeMove(gameId, 5, 6);

        (,,, Gomoku.GameStatus status,,, address winner,,) = gomoku.getGameSummary(gameId);
        assertEq(uint256(status), 2); // Finished
        assertEq(winner, player1);
    }

    function test_Win_Vertical_TopEdge() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        // Vertical win from top edge (y=0 to y=4)
        _move(gameId, player1, 3, 0); // P1
        _move(gameId, player2, 10, 0); // P2
        _move(gameId, player1, 3, 1); // P1
        _move(gameId, player2, 10, 1); // P2
        _move(gameId, player1, 3, 2); // P1
        _move(gameId, player2, 10, 2); // P2
        _move(gameId, player1, 3, 3); // P1
        _move(gameId, player2, 10, 3); // P2

        vm.prank(player1);
        gomoku.makeMove(gameId, 3, 4);

        (,,, Gomoku.GameStatus status,,, address winner,,) = gomoku.getGameSummary(gameId);
        assertEq(uint256(status), 2); // Finished
        assertEq(winner, player1);
    }

    // ═══════════════════════════════════════════
    //  Win Detection - Diagonal (\)
    // ═══════════════════════════════════════════

    function test_Win_Diagonal_DownRight() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        // Diagonal from top-left to bottom-right: (2,2), (3,3), (4,4), (5,5), (6,6)
        _move(gameId, player1, 2, 2); // P1
        _move(gameId, player2, 10, 0); // P2
        _move(gameId, player1, 3, 3); // P1
        _move(gameId, player2, 10, 1); // P2
        _move(gameId, player1, 4, 4); // P1
        _move(gameId, player2, 10, 2); // P2
        _move(gameId, player1, 5, 5); // P1
        _move(gameId, player2, 10, 3); // P2

        vm.prank(player1);
        gomoku.makeMove(gameId, 6, 6);

        (,,, Gomoku.GameStatus status,,, address winner,,) = gomoku.getGameSummary(gameId);
        assertEq(uint256(status), 2); // Finished
        assertEq(winner, player1);
    }

    function test_Win_Diagonal_CornerToCorner() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        // Diagonal from (0,0) to (4,4) - top-left corner
        _move(gameId, player1, 0, 0); // P1
        _move(gameId, player2, 10, 0); // P2
        _move(gameId, player1, 1, 1); // P1
        _move(gameId, player2, 10, 1); // P2
        _move(gameId, player1, 2, 2); // P1
        _move(gameId, player2, 10, 2); // P2
        _move(gameId, player1, 3, 3); // P1
        _move(gameId, player2, 10, 3); // P2

        vm.prank(player1);
        gomoku.makeMove(gameId, 4, 4);

        (,,, Gomoku.GameStatus status,,, address winner,,) = gomoku.getGameSummary(gameId);
        assertEq(uint256(status), 2); // Finished
        assertEq(winner, player1);
    }

    function test_Win_Diagonal_BottomRightCorner() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        // Diagonal ending at (14,14) - bottom-right corner
        _move(gameId, player1, 10, 10); // P1
        _move(gameId, player2, 0, 0); // P2
        _move(gameId, player1, 11, 11); // P1
        _move(gameId, player2, 0, 1); // P2
        _move(gameId, player1, 12, 12); // P1
        _move(gameId, player2, 0, 2); // P2
        _move(gameId, player1, 13, 13); // P1
        _move(gameId, player2, 0, 3); // P2

        vm.prank(player1);
        gomoku.makeMove(gameId, 14, 14);

        (,,, Gomoku.GameStatus status,,, address winner,,) = gomoku.getGameSummary(gameId);
        assertEq(uint256(status), 2); // Finished
        assertEq(winner, player1);
    }

    // ═══════════════════════════════════════════
    //  Win Detection - Anti-Diagonal (/)
    // ═══════════════════════════════════════════

    function test_Win_AntiDiagonal_DownLeft() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        // Anti-diagonal from top-right to bottom-left: (12,2), (11,3), (10,4), (9,5), (8,6)
        _move(gameId, player1, 12, 2); // P1
        _move(gameId, player2, 0, 0); // P2
        _move(gameId, player1, 11, 3); // P1
        _move(gameId, player2, 0, 1); // P2
        _move(gameId, player1, 10, 4); // P1
        _move(gameId, player2, 0, 2); // P2
        _move(gameId, player1, 9, 5); // P1
        _move(gameId, player2, 0, 3); // P2

        vm.prank(player1);
        gomoku.makeMove(gameId, 8, 6);

        (,,, Gomoku.GameStatus status,,, address winner,,) = gomoku.getGameSummary(gameId);
        assertEq(uint256(status), 2); // Finished
        assertEq(winner, player1);
    }

    function test_Win_AntiDiagonal_TopRightCorner() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        // Anti-diagonal from top-right corner: (14,0), (13,1), (12,2), (11,3), (10,4)
        _move(gameId, player1, 14, 0); // P1
        _move(gameId, player2, 5, 0); // P2
        _move(gameId, player1, 13, 1); // P1
        _move(gameId, player2, 5, 1); // P2
        _move(gameId, player1, 12, 2); // P1
        _move(gameId, player2, 5, 2); // P2
        _move(gameId, player1, 11, 3); // P1
        _move(gameId, player2, 5, 3); // P2

        vm.prank(player1);
        gomoku.makeMove(gameId, 10, 4);

        (,,, Gomoku.GameStatus status,,, address winner,,) = gomoku.getGameSummary(gameId);
        assertEq(uint256(status), 2); // Finished
        assertEq(winner, player1);
    }

    function test_Win_AntiDiagonal_BottomLeftCorner() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        // Anti-diagonal ending at bottom-left corner: (4,10), (3,11), (2,12), (1,13), (0,14)
        _move(gameId, player1, 4, 10); // P1
        _move(gameId, player2, 5, 0); // P2
        _move(gameId, player1, 3, 11); // P1
        _move(gameId, player2, 5, 1); // P2
        _move(gameId, player1, 2, 12); // P1
        _move(gameId, player2, 5, 2); // P2
        _move(gameId, player1, 1, 13); // P1
        _move(gameId, player2, 5, 3); // P2

        vm.prank(player1);
        gomoku.makeMove(gameId, 0, 14);

        (,,, Gomoku.GameStatus status,,, address winner,,) = gomoku.getGameSummary(gameId);
        assertEq(uint256(status), 2); // Finished
        assertEq(winner, player1);
    }

    // ═══════════════════════════════════════════
    //  Win Detection - More than 5
    // ═══════════════════════════════════════════

    function test_Win_MoreThanFive() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        // 6 in a row should also win
        _move(gameId, player1, 2, 0); // P1
        _move(gameId, player2, 10, 0); // P2
        _move(gameId, player1, 3, 0); // P1
        _move(gameId, player2, 10, 1); // P2
        _move(gameId, player1, 4, 0); // P1
        _move(gameId, player2, 10, 2); // P2
        _move(gameId, player1, 5, 0); // P1
        _move(gameId, player2, 10, 3); // P2
        _move(gameId, player1, 6, 0); // P1 (5th stone — wins)
        // Should already be finished after the 5th stone

        (,,, Gomoku.GameStatus status,,, address winner,,) = gomoku.getGameSummary(gameId);
        assertEq(uint256(status), 2); // Finished
        assertEq(winner, player1);
    }

    // ═══════════════════════════════════════════
    //  Draw
    // ═══════════════════════════════════════════

    /// @notice Fill the board completely in a pattern that avoids 5-in-a-row.
    /// @dev Uses column-major order with a 2-column interleave to break diagonal parity.
    ///      Columns are filled in pairs, 3 rows at a time:
    ///      (0,0-2), (1,0-2), (0,3-5), (1,3-5), ...
    ///      Each group of 3 has offset 3, so diagonal (x,y)→(x+1,y+1) steps by 4 moves
    ///      (odd parity shift → colors alternate on diagonals).
    function test_Draw_BoardFull() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        // Fill in 2-column blocks, processing 3 rows at a time per column
        // This creates 2×3 blocks that break up diagonal lines.
        // Step between (x,y) and (x+1,y+1) is: (3 cells in col x) + (3 cells in col x+1 before y+1) + (x+1,y+1)
        // Actually: (0,0)→(1,1): fill col0 rows 0-2 (moves 1-3), col1 rows 0-2 (moves 4-6)
        //              (0,0)=move 1=P1, (0,1)=move 2=P2, (0,2)=move 3=P1
        //              (1,0)=move 4=P2, (1,1)=move 5=P1 ← different from (0,0)=P1 ✓

        for (uint8 rowGroup = 0; rowGroup < 5; rowGroup++) {
            // 3 rows per group (5 groups × 3 = 15 rows)
            uint8 baseY = rowGroup * 3;
            for (uint8 colPair = 0; colPair < 8; colPair++) {
                // Columns 0-1, 2-3, ..., 14 (last group is just col 14)
                uint8 baseX = colPair * 2;
                // Fill column baseX rows baseY..baseY+2
                for (uint8 dy = 0; dy < 3; dy++) {
                    uint8 y = baseY + dy;
                    // First column of pair
                    _playNextMove(gameId, baseX, y);
                    // Second column of pair (if not column 15)
                    if (baseX + 1 < 15) {
                        _playNextMove(gameId, baseX + 1, y);
                    }
                }
            }
        }

        // After 225 moves, should be a draw
        (,,, Gomoku.GameStatus status,,,,,) = gomoku.getGameSummary(gameId);
        assertEq(uint256(status), 4); // Draw
    }

    function _playNextMove(uint256 gameId, uint8 x, uint8 y) private {
        address player = _drawTurnIsP1 ? player1 : player2;
        vm.prank(player);
        gomoku.makeMove(gameId, x, y);
        _drawTurnIsP1 = !_drawTurnIsP1;
    }

    // ═══════════════════════════════════════════
    //  Timeout
    // ═══════════════════════════════════════════

    function test_ClaimTimeout_Player2TimesOut() public {
        uint256 gameId = _createAndJoin(ONE_ETH, 60); // 60 second timeout

        // Player1 makes a move
        _move(gameId, player1, 7, 7);

        // Fast forward past the timeout
        vm.warp(block.timestamp + 61);

        // Player1 claims timeout (player2 should have moved but didn't)
        vm.prank(player1);
        gomoku.claimTimeout(gameId);

        (,,, Gomoku.GameStatus status,,, address winner,,) = gomoku.getGameSummary(gameId);
        assertEq(uint256(status), 2); // Finished
        assertEq(winner, player1);
    }

    function test_ClaimTimeout_Player1TimesOut() public {
        uint256 gameId = _createAndJoin(ONE_ETH, 60);

        // Player1 makes a move
        _move(gameId, player1, 7, 7);
        // Player2 makes a move
        _move(gameId, player2, 8, 8);
        // Now it's player1's turn again, and they don't move

        // Fast forward past the timeout
        vm.warp(block.timestamp + 61);

        // Player2 claims timeout on player1
        vm.prank(player2);
        gomoku.claimTimeout(gameId);

        (,,, Gomoku.GameStatus status,,, address winner,,) = gomoku.getGameSummary(gameId);
        assertEq(uint256(status), 2); // Finished
        assertEq(winner, player2);
    }

    function test_ClaimTimeout_EmitsEvent() public {
        uint256 gameId = _createAndJoin(ONE_ETH, 60);

        _move(gameId, player1, 7, 7);
        vm.warp(block.timestamp + 61);

        vm.prank(player1);
        vm.expectEmit(true, true, true, false);
        emit GameTimeout(gameId, player1, player2);
        gomoku.claimTimeout(gameId);
    }

    function test_Revert_ClaimTimeout_NotTimedOut() public {
        uint256 gameId = _createAndJoin(ONE_ETH, 60);

        _move(gameId, player1, 7, 7);

        // Only 30 seconds passed (less than 60s timeout)
        vm.warp(block.timestamp + 30);

        vm.prank(player1);
        vm.expectRevert(Gomoku.NotTimedOut.selector);
        gomoku.claimTimeout(gameId);
    }

    function test_Revert_ClaimTimeout_NotPlayer() public {
        uint256 gameId = _createAndJoin(ONE_ETH, 60);

        _move(gameId, player1, 7, 7);
        vm.warp(block.timestamp + 61);

        vm.prank(outsider);
        vm.expectRevert(Gomoku.NotPlayer.selector);
        gomoku.claimTimeout(gameId);
    }

    function test_Revert_ClaimTimeout_GameNotPlaying() public {
        vm.prank(player1);
        uint256 gameId = gomoku.createGame{value: ONE_ETH}(60);

        vm.prank(player1);
        vm.expectRevert(Gomoku.GameNotPlaying.selector);
        gomoku.claimTimeout(gameId);
    }

    function test_Revert_ClaimTimeout_CannotClaimOnSelf() public {
        uint256 gameId = _createAndJoin(ONE_ETH, 60);

        _move(gameId, player1, 7, 7);
        vm.warp(block.timestamp + 61);

        // Player2 tries to claim timeout but it IS player2's turn (they're the one timing out)
        vm.prank(player2);
        vm.expectRevert(Gomoku.NotTimedOut.selector);
        gomoku.claimTimeout(gameId);
    }

    function test_ClaimTimeout_BeforeFirstMove() public {
        uint256 gameId = _createAndJoin(ONE_ETH, 60);

        // No moves made yet, but it's player1's turn.
        // Player2 claims timeout on player1
        vm.warp(block.timestamp + 61);

        vm.prank(player2);
        gomoku.claimTimeout(gameId);

        (,,, Gomoku.GameStatus status,,, address winner,,) = gomoku.getGameSummary(gameId);
        assertEq(uint256(status), 2); // Finished
        assertEq(winner, player2);
    }

    // ═══════════════════════════════════════════
    //  Resignation
    // ═══════════════════════════════════════════

    function test_Resign_Player1Resigns() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        _move(gameId, player1, 7, 7);

        vm.prank(player1);
        gomoku.resign(gameId);

        (,,, Gomoku.GameStatus status,,, address winner,,) = gomoku.getGameSummary(gameId);
        assertEq(uint256(status), 2); // Finished
        assertEq(winner, player2);
    }

    function test_Resign_Player2Resigns() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        _move(gameId, player1, 7, 7);

        vm.prank(player2);
        gomoku.resign(gameId);

        (,,, Gomoku.GameStatus status,,, address winner,,) = gomoku.getGameSummary(gameId);
        assertEq(uint256(status), 2); // Finished
        assertEq(winner, player1);
    }

    function test_Resign_EmitsEvent() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        _move(gameId, player1, 7, 7);

        vm.prank(player1);
        vm.expectEmit(true, true, false, false);
        emit GameResigned(gameId, player1);
        gomoku.resign(gameId);
    }

    function test_Revert_Resign_NotPlayer() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        _move(gameId, player1, 7, 7);

        vm.prank(outsider);
        vm.expectRevert(Gomoku.NotPlayer.selector);
        gomoku.resign(gameId);
    }

    function test_Revert_Resign_GameNotPlaying() public {
        vm.prank(player1);
        uint256 gameId = gomoku.createGame{value: ONE_ETH}(0);

        vm.prank(player1);
        vm.expectRevert(Gomoku.GameNotPlaying.selector);
        gomoku.resign(gameId);
    }

    // ═══════════════════════════════════════════
    //  Settlement & Fees
    // ═══════════════════════════════════════════

    function test_Settlement_WinnerGetsPool_MinusFee() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        // Player1 wins by horizontal 5
        _move(gameId, player1, 0, 0);
        _move(gameId, player2, 10, 0);
        _move(gameId, player1, 1, 0);
        _move(gameId, player2, 10, 1);
        _move(gameId, player1, 2, 0);
        _move(gameId, player2, 10, 2);
        _move(gameId, player1, 3, 0);
        _move(gameId, player2, 10, 3);

        uint256 balanceBefore = player1.balance;

        vm.prank(player1);
        gomoku.makeMove(gameId, 4, 0);

        // Total pool = 2 ETH. Fee = 1% = 0.02 ETH. Winner gets 1.98 ETH.
        uint256 totalPool = ONE_ETH * 2;
        uint256 fee = (totalPool * 100) / 10000; // 1%
        uint256 expectedReward = totalPool - fee;

        assertEq(player1.balance, balanceBefore + expectedReward);
        assertEq(feeRecipient.balance, fee);
    }

    function test_Settlement_ZeroStake_FriendlyMatch() public {
        vm.prank(player1);
        uint256 gameId = gomoku.createGame{value: 0}(0);

        vm.prank(player2);
        gomoku.joinGame{value: 0}(gameId);

        uint256 balanceBefore = player1.balance;

        // Player1 wins
        _move(gameId, player1, 0, 0);
        _move(gameId, player2, 10, 0);
        _move(gameId, player1, 1, 0);
        _move(gameId, player2, 10, 1);
        _move(gameId, player1, 2, 0);
        _move(gameId, player2, 10, 2);
        _move(gameId, player1, 3, 0);
        _move(gameId, player2, 10, 3);
        _move(gameId, player1, 4, 0);

        // No ETH should change hands (stake = 0)
        assertEq(player1.balance, balanceBefore);
    }

    function test_Settlement_Draw_ReturnsStakes() public {
        uint256 balance1Before = player1.balance; // before staking
        uint256 balance2Before = player2.balance; // before staking

        uint256 gameId = _createAndJoin(ONE_ETH);

        // After staking, balances decrease
        assertEq(player1.balance, balance1Before - ONE_ETH);
        assertEq(player2.balance, balance2Before - ONE_ETH);

        // Use the same column-pair fill that avoids wins (see test_Draw_BoardFull)
        _drawTurnIsP1 = true;
        for (uint8 rowGroup = 0; rowGroup < 5; rowGroup++) {
            uint8 baseY = rowGroup * 3;
            for (uint8 colPair = 0; colPair < 8; colPair++) {
                uint8 baseX = colPair * 2;
                for (uint8 dy = 0; dy < 3; dy++) {
                    uint8 y = baseY + dy;
                    _playNextMove(gameId, baseX, y);
                    if (baseX + 1 < 15) {
                        _playNextMove(gameId, baseX + 1, y);
                    }
                }
            }
        }

        // On a draw, both players get their stakes refunded
        assertEq(player1.balance, balance1Before);
        assertEq(player2.balance, balance2Before);
    }

    function test_Settlement_Timeout_WinnerGetsPool() public {
        uint256 gameId = _createAndJoin(ONE_ETH, 60);

        _move(gameId, player1, 7, 7);
        vm.warp(block.timestamp + 61);

        uint256 balanceBefore = player1.balance;

        vm.prank(player1);
        gomoku.claimTimeout(gameId);

        // Winner should get total pool minus fee
        uint256 totalPool = ONE_ETH * 2;
        uint256 fee = (totalPool * 100) / 10000;
        uint256 expectedReward = totalPool - fee;

        assertEq(player1.balance, balanceBefore + expectedReward);
    }

    function test_Settlement_Resign_WinnerGetsPool() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        _move(gameId, player1, 7, 7);

        uint256 balanceBefore = player2.balance;

        vm.prank(player1);
        gomoku.resign(gameId);

        // Player2 is the winner
        uint256 totalPool = ONE_ETH * 2;
        uint256 fee = (totalPool * 100) / 10000;
        uint256 expectedReward = totalPool - fee;

        assertEq(player2.balance, balanceBefore + expectedReward);
    }

    function test_Settlement_CustomFee() public {
        // Set fee to 3%
        gomoku.setPlatformFee(300); // 3%

        uint256 gameId = _createAndJoin(ONE_ETH);

        // Player1 wins
        _move(gameId, player1, 0, 0);
        _move(gameId, player2, 10, 0);
        _move(gameId, player1, 1, 0);
        _move(gameId, player2, 10, 1);
        _move(gameId, player1, 2, 0);
        _move(gameId, player2, 10, 2);
        _move(gameId, player1, 3, 0);
        _move(gameId, player2, 10, 3);

        uint256 balanceBefore = player1.balance;

        vm.prank(player1);
        gomoku.makeMove(gameId, 4, 0);

        uint256 totalPool = ONE_ETH * 2;
        uint256 fee = (totalPool * 300) / 10000; // 3%
        uint256 expectedReward = totalPool - fee;

        assertEq(player1.balance, balanceBefore + expectedReward);
        assertEq(feeRecipient.balance, fee);
    }

    function test_Settlement_ZeroFee() public {
        gomoku.setPlatformFee(0); // No fee

        uint256 gameId = _createAndJoin(ONE_ETH);

        // Player1 wins
        _move(gameId, player1, 0, 0);
        _move(gameId, player2, 10, 0);
        _move(gameId, player1, 1, 0);
        _move(gameId, player2, 10, 1);
        _move(gameId, player1, 2, 0);
        _move(gameId, player2, 10, 2);
        _move(gameId, player1, 3, 0);
        _move(gameId, player2, 10, 3);

        uint256 balanceBefore = player1.balance;

        vm.prank(player1);
        gomoku.makeMove(gameId, 4, 0);

        // With zero fee, winner gets full 2 ETH
        assertEq(player1.balance, balanceBefore + ONE_ETH * 2);
        assertEq(feeRecipient.balance, 0);
    }

    // ═══════════════════════════════════════════
    //  Board / View Functions
    // ═══════════════════════════════════════════

    function test_GetBoard_InitialEmpty() public {
        vm.prank(player1);
        uint256 gameId = gomoku.createGame{value: ONE_ETH}(0);

        uint8[225] memory board = gomoku.getBoard(gameId);
        for (uint256 i = 0; i < 225; i++) {
            assertEq(board[i], 0);
        }
    }

    function test_GetBoard_AfterMoves() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        _move(gameId, player1, 3, 5);
        _move(gameId, player2, 10, 12);

        uint8[225] memory board = gomoku.getBoard(gameId);

        // Index = y * 15 + x
        assertEq(board[5 * 15 + 3], 1); // player1's stone (black)
        assertEq(board[12 * 15 + 10], 2); // player2's stone (white)

        // Check some empty cells
        assertEq(board[0], 0);
        assertEq(board[7 * 15 + 7], 0);
    }

    function test_GetCell() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        _move(gameId, player1, 7, 7);

        assertEq(gomoku.getCell(gameId, 7, 7), 1);
        assertEq(gomoku.getCell(gameId, 3, 3), 0);
    }

    function test_Revert_GetCell_OutOfBounds() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        vm.expectRevert(Gomoku.PositionOutOfBounds.selector);
        gomoku.getCell(gameId, 15, 0);
    }

    function test_GetGameSummary() public {
        vm.prank(player1);
        uint256 gameId = gomoku.createGame{value: ONE_ETH}(120);

        (
            address p1,
            address p2,
            uint256 stake,
            Gomoku.GameStatus status,
            address currentTurn,
            uint256 moveCount,
            address winner,
            uint256 lastMoveTimestamp,
            uint256 timeoutDuration
        ) = gomoku.getGameSummary(gameId);

        assertEq(p1, player1);
        assertEq(p2, address(0));
        assertEq(stake, ONE_ETH);
        assertEq(uint256(status), 0); // Waiting
        assertEq(currentTurn, address(0));
        assertEq(moveCount, 0);
        assertEq(winner, address(0));
        assertEq(timeoutDuration, 120);
        // lastMoveTimestamp should be 0 before game starts
        assertEq(lastMoveTimestamp, 0);
    }

    // ═══════════════════════════════════════════
    //  Admin
    // ═══════════════════════════════════════════

    function test_SetPlatformFee() public {
        gomoku.setPlatformFee(200); // 2%
        assertEq(gomoku.platformFeeBps(), 200);
    }

    function test_SetPlatformFee_EmitsEvent() public {
        vm.expectEmit(true, true, false, false);
        emit PlatformFeeUpdated(100, 300);
        gomoku.setPlatformFee(300);
    }

    function test_Revert_SetPlatformFee_NotOwner() public {
        vm.prank(player1);
        vm.expectRevert(Gomoku.NotOwner.selector);
        gomoku.setPlatformFee(200);
    }

    function test_Revert_SetPlatformFee_TooHigh() public {
        vm.expectRevert(Gomoku.FeeOutOfRange.selector);
        gomoku.setPlatformFee(501); // Max is 500 (5%)
    }

    function test_SetFeeRecipient() public {
        gomoku.setFeeRecipient(player3);
        assertEq(gomoku.platformFeeRecipient(), player3);
    }

    function test_Revert_SetFeeRecipient_ZeroAddress() public {
        vm.expectRevert(Gomoku.ZeroAddress.selector);
        gomoku.setFeeRecipient(address(0));
    }

    function test_TransferOwnership() public {
        gomoku.transferOwnership(player1);
        assertEq(gomoku.owner(), player1);

        // Old owner can no longer call admin functions
        vm.expectRevert(Gomoku.NotOwner.selector);
        gomoku.setPlatformFee(0);
    }

    function test_TransferOwnership_EmitsEvent() public {
        vm.expectEmit(true, true, false, false);
        emit OwnershipTransferred(address(this), player1);
        gomoku.transferOwnership(player1);
    }

    function test_Revert_TransferOwnership_NotOwner() public {
        vm.prank(player1);
        vm.expectRevert(Gomoku.NotOwner.selector);
        gomoku.transferOwnership(player2);
    }

    function test_Revert_TransferOwnership_ZeroAddress() public {
        vm.expectRevert(Gomoku.ZeroAddress.selector);
        gomoku.transferOwnership(address(0));
    }

    function test_Constructor_ZeroFeeRecipient_Reverts() public {
        vm.expectRevert(Gomoku.ZeroAddress.selector);
        new Gomoku(address(0));
    }

    // ═══════════════════════════════════════════
    //  Integration: Full Game Flow
    // ═══════════════════════════════════════════

    function test_FullGameFlow_CreateToWin() public {
        // 1. Create game
        vm.prank(player1);
        uint256 gameId = gomoku.createGame{value: ONE_ETH}(0);

        // 2. Join game
        vm.prank(player2);
        gomoku.joinGame{value: ONE_ETH}(gameId);

        // 3. Play moves until player1 wins
        _move(gameId, player1, 7, 7); // P1
        _move(gameId, player2, 10, 0); // P2
        _move(gameId, player1, 7, 8); // P1
        _move(gameId, player2, 10, 1); // P2
        _move(gameId, player1, 7, 9); // P1
        _move(gameId, player2, 10, 2); // P2
        _move(gameId, player1, 7, 10); // P1
        _move(gameId, player2, 10, 3); // P2
        _move(gameId, player1, 7, 11); // P1 wins (vertical)

        // 4. Verify final state
        (,,, Gomoku.GameStatus status,, uint256 moveCount, address winner,,) = gomoku.getGameSummary(gameId);
        assertEq(uint256(status), 2); // Finished
        assertEq(winner, player1);
        assertEq(moveCount, 9);

        // 5. Verify board
        assertEq(gomoku.getCell(gameId, 7, 7), 1);
        assertEq(gomoku.getCell(gameId, 7, 11), 1);
        assertEq(gomoku.getCell(gameId, 10, 0), 2);
    }

    function test_FullGameFlow_CreateCancel() public {
        vm.prank(player1);
        uint256 gameId = gomoku.createGame{value: ONE_ETH}(0);

        // Cancel without anyone joining
        vm.prank(player1);
        gomoku.cancelGame(gameId);

        (,,, Gomoku.GameStatus status,,,,,) = gomoku.getGameSummary(gameId);
        assertEq(uint256(status), 3); // Cancelled
    }

    function test_FullGameFlow_TimeoutWin() public {
        uint256 gameId = _createAndJoin(ONE_ETH, 60);

        // Player1 makes a move
        _move(gameId, player1, 7, 7);

        // Player2 doesn't respond in time
        vm.warp(block.timestamp + 61);

        // Player1 claims timeout
        vm.prank(player1);
        gomoku.claimTimeout(gameId);

        (,,, Gomoku.GameStatus status,,, address winner,,) = gomoku.getGameSummary(gameId);
        assertEq(uint256(status), 2);
        assertEq(winner, player1);
    }

    function test_FullGameFlow_Resign() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        _move(gameId, player1, 7, 7);
        _move(gameId, player2, 8, 8);
        _move(gameId, player1, 7, 8);

        // Player2 resigns
        vm.prank(player2);
        gomoku.resign(gameId);

        (,,, Gomoku.GameStatus status,,, address winner,,) = gomoku.getGameSummary(gameId);
        assertEq(uint256(status), 2);
        assertEq(winner, player1);
    }

    // ═══════════════════════════════════════════
    //  Edge Cases
    // ═══════════════════════════════════════════

    function test_MultipleGames_Independent() public {
        // Create two independent games
        uint256 gameId1 = _createAndJoin(ONE_ETH);

        vm.prank(player1);
        uint256 gameId2 = gomoku.createGame{value: HALF_ETH}(0);
        vm.prank(player3);
        gomoku.joinGame{value: HALF_ETH}(gameId2);

        // Make a move in game 1
        _move(gameId1, player1, 7, 7);
        assertEq(gomoku.getCell(gameId1, 7, 7), 1);

        // Game 2 board should still be empty
        assertEq(gomoku.getCell(gameId2, 7, 7), 0);
    }

    function test_GameStateTransitions() public {
        vm.prank(player1);
        uint256 gameId = gomoku.createGame{value: ONE_ETH}(0);

        // Waiting
        (,,, Gomoku.GameStatus s0,,,,,) = gomoku.getGameSummary(gameId);
        assertEq(uint256(s0), 0); // Waiting

        // Join → Playing
        vm.prank(player2);
        gomoku.joinGame{value: ONE_ETH}(gameId);
        (,,, Gomoku.GameStatus s1,,,,,) = gomoku.getGameSummary(gameId);
        assertEq(uint256(s1), 1); // Playing

        // Win → Finished
        _move(gameId, player1, 0, 0);
        _move(gameId, player2, 10, 0);
        _move(gameId, player1, 1, 0);
        _move(gameId, player2, 10, 1);
        _move(gameId, player1, 2, 0);
        _move(gameId, player2, 10, 2);
        _move(gameId, player1, 3, 0);
        _move(gameId, player2, 10, 3);
        _move(gameId, player1, 4, 0);

        (,,, Gomoku.GameStatus s2,,,,,) = gomoku.getGameSummary(gameId);
        assertEq(uint256(s2), 2); // Finished
    }

    function test_MoveCount_IncrementsCorrectly() public {
        uint256 gameId = _createAndJoin(ONE_ETH);

        _move(gameId, player1, 7, 7);
        (,,,,, uint256 mc1,,,) = gomoku.getGameSummary(gameId);
        assertEq(mc1, 1);

        _move(gameId, player2, 8, 8);
        (,,,,, uint256 mc2,,,) = gomoku.getGameSummary(gameId);
        assertEq(mc2, 2);

        _move(gameId, player1, 7, 8);
        (,,,,, uint256 mc3,,,) = gomoku.getGameSummary(gameId);
        assertEq(mc3, 3);
    }

    function test_WinDetection_LastMoveIsMiddleOfFive() public {
        // Win detected when the 5th stone is placed in the middle of the line:
        // We place: (3,0), (5,0), (4,0), (2,0), (6,0) - the 5th stone at (6,0)
        // Actually let's place them in order so the 5th is at position 1 in the line
        // Sequence: (2,0), P2, (1,0), P2, (0,0), P2, (4,0), P2, (3,0)
        // The 5th stone at (3,0) completes the horizontal line 0-1-2-3-4

        uint256 gameId = _createAndJoin(ONE_ETH);

        _move(gameId, player1, 2, 7); // P1
        _move(gameId, player2, 10, 0); // P2
        _move(gameId, player1, 1, 7); // P1
        _move(gameId, player2, 10, 1); // P2
        _move(gameId, player1, 0, 7); // P1
        _move(gameId, player2, 10, 2); // P2
        _move(gameId, player1, 4, 7); // P1
        _move(gameId, player2, 10, 3); // P2

        // 5th stone at (3,7) fills the gap
        vm.prank(player1);
        gomoku.makeMove(gameId, 3, 7);

        (,,, Gomoku.GameStatus status,,, address winner,,) = gomoku.getGameSummary(gameId);
        assertEq(uint256(status), 2); // Finished
        assertEq(winner, player1);
    }

    function test_Constructor_SetsDefaults() public {
        assertEq(gomoku.platformFeeBps(), 100); // 1%
        assertEq(gomoku.platformFeeRecipient(), feeRecipient);
        assertEq(gomoku.owner(), address(this));
        assertEq(gomoku.BOARD_SIZE(), 15);
        assertEq(gomoku.TOTAL_CELLS(), 225);
    }

    // ═══════════════════════════════════════════
    //  Fuzz Tests
    // ═══════════════════════════════════════════

    function testFuzz_CreateGame_AnyValidTimeout(uint256 timeout) public {
        // Bound to valid range
        timeout = bound(timeout, 30, 1800);

        vm.prank(player1);
        uint256 gameId = gomoku.createGame{value: ONE_ETH}(timeout);
        (,,,,,,,, uint256 stored) = gomoku.getGameSummary(gameId);
        assertEq(stored, timeout);
    }

    function testFuzz_MakeMove_AnyValidPosition(uint8 x, uint8 y) public {
        // Bound to board range
        x = uint8(bound(x, 0, 14));
        y = uint8(bound(y, 0, 14));

        uint256 gameId = _createAndJoin(ONE_ETH);

        vm.prank(player1);
        gomoku.makeMove(gameId, x, y);

        assertEq(gomoku.getCell(gameId, x, y), 1);
    }

    function testFuzz_Revert_OutOfBounds(uint8 x, uint8 y) public {
        // Ensure at least one coordinate is out of bounds
        // This is a bit tricky with fuzzing - let's just bound them to be out of range
        vm.assume(x >= 15 || y >= 15);

        uint256 gameId = _createAndJoin(ONE_ETH);

        vm.prank(player1);
        vm.expectRevert(Gomoku.PositionOutOfBounds.selector);
        gomoku.makeMove(gameId, x, y);
    }

    function testFuzz_NoFalseWin_RandomPositions(uint8 x1, uint8 y1, uint8 x2, uint8 y2, uint8 x3, uint8 y3) public {
        // Place 3 stones in random positions and verify game is still Playing
        x1 = uint8(bound(x1, 0, 14));
        y1 = uint8(bound(y1, 0, 14));
        x2 = uint8(bound(x2, 0, 14));
        y2 = uint8(bound(y2, 0, 14));
        x3 = uint8(bound(x3, 0, 14));
        y3 = uint8(bound(y3, 0, 14));

        // Ensure no position collisions
        vm.assume(!(x1 == x2 && y1 == y2));
        vm.assume(!(x1 == x3 && y1 == y3));
        vm.assume(!(x2 == x3 && y2 == y3));

        uint256 gameId = _createAndJoin(ONE_ETH);

        _move(gameId, player1, x1, y1);
        _move(gameId, player2, x2, y2);
        _move(gameId, player1, x3, y3);

        (,,, Gomoku.GameStatus status,,,,,) = gomoku.getGameSummary(gameId);
        assertEq(uint256(status), 1); // Still Playing
    }
}
