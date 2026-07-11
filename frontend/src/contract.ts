import { parseAbi, type Address } from 'viem'

export const GOMOKU_ADDRESS = (
  import.meta.env.VITE_GOMOKU_ADDRESS ??
  '0xA063021Fd0C6906C03271AFC41b2286e27db741C'
) as Address

export const GOMOKU_DEPLOYMENT_BLOCK = 43_851_016n

export const gomokuAbi = parseAbi([
  'function gameCounter() view returns (uint256)',
  'function getBoard(uint256 gameId) view returns (uint8[225])',
  'function getGameSummary(uint256 gameId) view returns (address player1, address player2, uint256 stake, uint8 status, address currentTurn, uint256 moveCount, address winner, uint256 lastMoveTimestamp, uint256 timeoutDuration)',
  'function createGame(uint256 timeoutDuration) payable returns (uint256 gameId)',
  'function joinGame(uint256 gameId) payable',
  'function cancelGame(uint256 gameId)',
  'function makeMove(uint256 gameId, uint8 x, uint8 y)',
  'function claimTimeout(uint256 gameId)',
  'function resign(uint256 gameId)',
  'event GameCreated(uint256 indexed gameId, address indexed player1, uint256 stake, uint256 timeoutDuration)',
  'event GameJoined(uint256 indexed gameId, address indexed player2)',
  'event GameCancelled(uint256 indexed gameId)',
  'event MoveMade(uint256 indexed gameId, address indexed player, uint8 x, uint8 y, uint256 moveNumber)',
  'event GameFinished(uint256 indexed gameId, address indexed winner, uint256 reward)',
  'event GameResigned(uint256 indexed gameId, address indexed resigner)',
  'event GameTimeout(uint256 indexed gameId, address indexed winner, address indexed timeoutPlayer)',
  'event GameDraw(uint256 indexed gameId)',
])

export const ZERO_ADDRESS = '0x0000000000000000000000000000000000000000'

export const GAME_STATUS = ['等待加入', '对战中', '已结束', '已取消', '和棋'] as const

export type GameSummary = {
  id: bigint
  player1: Address
  player2: Address
  stake: bigint
  status: number
  currentTurn: Address
  moveCount: bigint
  winner: Address
  lastMoveTimestamp: bigint
  timeoutDuration: bigint
}

export function toGameSummary(
  id: bigint,
  value: readonly unknown[],
): GameSummary {
  return {
    id,
    player1: value[0] as Address,
    player2: value[1] as Address,
    stake: value[2] as bigint,
    status: Number(value[3]),
    currentTurn: value[4] as Address,
    moveCount: value[5] as bigint,
    winner: value[6] as Address,
    lastMoveTimestamp: value[7] as bigint,
    timeoutDuration: value[8] as bigint,
  }
}
