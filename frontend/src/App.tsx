import { useCallback, useEffect, useMemo, useState } from 'react'
import {
  formatEther,
  parseEther,
  type Address,
  type Hash,
} from 'viem'
import { monadTestnet } from 'wagmi/chains'
import {
  useBalance,
  useConnect,
  useConnection,
  useConnectors,
  useDisconnect,
  usePublicClient,
  useReadContract,
  useReadContracts,
  useSwitchChain,
  useWaitForTransactionReceipt,
  useWatchContractEvent,
  useWriteContract,
} from 'wagmi'

import {
  GAME_STATUS,
  GOMOKU_ADDRESS,
  GOMOKU_DEPLOYMENT_BLOCK,
  ZERO_ADDRESS,
  gomokuAbi,
  toGameSummary,
  type GameSummary,
} from './contract'

type View = { type: 'lobby' } | { type: 'game'; gameId: bigint }
type LobbyFilter = 'open' | 'active' | 'mine' | 'all'
type Settlement = { reward: bigint; transactionHash: Hash }

const explorerUrl = monadTestnet.blockExplorers.default.url

function shortAddress(address?: string, size = 4) {
  if (!address) return '未连接'
  return `${address.slice(0, size + 2)}...${address.slice(-size)}`
}

function sameAddress(a?: string, b?: string) {
  return Boolean(a && b && a.toLowerCase() === b.toLowerCase())
}

function formatMon(value: bigint, digits = 3) {
  const amount = Number(formatEther(value))
  return `${amount.toLocaleString('zh-CN', {
    maximumFractionDigits: digits,
  })} MON`
}

function formatError(error: unknown) {
  if (!(error instanceof Error)) return '交易未完成，请稍后重试。'
  const message = error.message.split('\n')[0]
  if (message.includes('User rejected') || message.includes('User denied')) {
    return '你取消了钱包签名。'
  }
  if (message.includes('NotYourTurn')) return '现在还没轮到你。'
  if (message.includes('PositionOccupied')) return '这个位置已经有棋子了。'
  if (message.includes('NotTimedOut')) return '当前回合还没有超时。'
  if (message.includes('IncorrectStake')) return '加入金额与房主押注不一致。'
  if (message.includes('GameNotPlaying')) return '这局棋当前不能进行该操作。'
  return message.length > 120 ? '交易执行失败，请检查钱包和网络。' : message
}

function App() {
  const [view, setView] = useState<View>({ type: 'lobby' })

  return (
    <div className="app-shell">
      <Header onHome={() => setView({ type: 'lobby' })} />
      <main className="page-shell">
        {view.type === 'lobby' ? (
          <Lobby onOpenGame={(gameId) => setView({ type: 'game', gameId })} />
        ) : (
          <GameRoom
            gameId={view.gameId}
            onBack={() => setView({ type: 'lobby' })}
          />
        )}
      </main>
      <footer className="site-footer">
        <span>MONOKU</span>
        <span>全链五子棋运行于 Monad Testnet</span>
        <a
          href={`${explorerUrl}/address/${GOMOKU_ADDRESS}`}
          target="_blank"
          rel="noreferrer"
        >
          查看合约
        </a>
      </footer>
    </div>
  )
}

function Header({ onHome }: { onHome: () => void }) {
  const connection = useConnection()
  const address = connection.addresses?.[0]
  const connectors = useConnectors()
  const { connect, status: connectStatus, error: connectError } = useConnect()
  const { disconnect } = useDisconnect()
  const { switchChain, isPending: isSwitching } = useSwitchChain()
  const { data: balance } = useBalance({
    address,
    chainId: monadTestnet.id,
    query: { enabled: Boolean(address) },
  })
  const [walletOpen, setWalletOpen] = useState(false)
  const wrongNetwork =
    connection.status === 'connected' && connection.chainId !== monadTestnet.id

  return (
    <header className="topbar">
      <button className="brand" type="button" onClick={onHome}>
        <span className="brand-mark">五</span>
        <span>
          <strong>MONOKU</strong>
          <small>ON-CHAIN GOMOKU</small>
        </span>
      </button>

      <div className="network-lockup">
        <span className="network-indicator" aria-hidden="true" />
        Monad Testnet
      </div>

      <div className="wallet-area">
        {connection.status === 'connected' ? (
          <>
            {wrongNetwork && (
              <button
                className="button button-accent button-compact"
                type="button"
                onClick={() => switchChain({ chainId: monadTestnet.id })}
                disabled={isSwitching}
              >
                {isSwitching ? '切换中' : '切换网络'}
              </button>
            )}
            <button
              className="wallet-button"
              type="button"
              onClick={() => setWalletOpen((open) => !open)}
              aria-expanded={walletOpen}
            >
              <span>{shortAddress(address)}</span>
              <small>{balance ? formatMon(balance.value, 2) : '读取余额'}</small>
            </button>
            {walletOpen && (
              <div className="wallet-popover">
                <div>
                  <span>已连接账户</span>
                  <strong>{shortAddress(address, 6)}</strong>
                </div>
                <a
                  href={`${explorerUrl}/address/${address}`}
                  target="_blank"
                  rel="noreferrer"
                >
                  在浏览器查看
                </a>
                <button type="button" onClick={() => disconnect()}>
                  断开连接
                </button>
              </div>
            )}
          </>
        ) : (
          <div className="connect-wrap">
            <button
              className="button button-accent"
              type="button"
              disabled={connectStatus === 'pending'}
              onClick={() => {
                if (connectors.length === 1) {
                  connect({ connector: connectors[0] })
                } else {
                  setWalletOpen((open) => !open)
                }
              }}
            >
              {connectStatus === 'pending' ? '等待钱包' : '连接钱包'}
            </button>
            {walletOpen && connectors.length > 1 && (
              <div className="wallet-popover connector-popover">
                <div>
                  <span>选择钱包</span>
                  <strong>连接浏览器钱包</strong>
                </div>
                {connectors.map((connector) => (
                  <button
                    key={connector.uid}
                    type="button"
                    onClick={() => {
                      connect({ connector })
                      setWalletOpen(false)
                    }}
                  >
                    {connector.name}
                  </button>
                ))}
              </div>
            )}
            {connectError && (
              <span className="connect-error">{formatError(connectError)}</span>
            )}
          </div>
        )}
      </div>
    </header>
  )
}

function Lobby({ onOpenGame }: { onOpenGame: (gameId: bigint) => void }) {
  const connection = useConnection()
  const address = connection.addresses?.[0]
  const [filter, setFilter] = useState<LobbyFilter>('open')
  const [lookupId, setLookupId] = useState('')
  const {
    data: gameCounter = 0n,
    isLoading: isCounterLoading,
    isError: isCounterError,
    refetch: refetchCounter,
  } = useReadContract({
    address: GOMOKU_ADDRESS,
    abi: gomokuAbi,
    functionName: 'gameCounter',
    chainId: monadTestnet.id,
    query: { refetchInterval: 5_000 },
  })

  const gameIds = useMemo(() => {
    const size = Number(gameCounter > 24n ? 24n : gameCounter)
    return Array.from({ length: size }, (_, index) => gameCounter - BigInt(index))
  }, [gameCounter])

  const contracts = useMemo(
    () =>
      gameIds.map((gameId) => ({
        address: GOMOKU_ADDRESS,
        abi: gomokuAbi,
        functionName: 'getGameSummary' as const,
        args: [gameId] as const,
        chainId: monadTestnet.id,
      })),
    [gameIds],
  )

  const {
    data: gameResults,
    isLoading: areGamesLoading,
    isError: areGamesError,
    refetch: refetchGames,
  } = useReadContracts({
    contracts,
    allowFailure: true,
    query: { enabled: contracts.length > 0, refetchInterval: 5_000 },
  })

  const games = useMemo(() => {
    if (!gameResults) return []
    return gameResults.flatMap((result, index) => {
      if (result.status !== 'success' || !Array.isArray(result.result)) return []
      return [toGameSummary(gameIds[index], result.result)]
    })
  }, [gameIds, gameResults])

  const filteredGames = games.filter((game) => {
    if (filter === 'open') return game.status === 0
    if (filter === 'active') return game.status === 1
    if (filter === 'mine') {
      return sameAddress(address, game.player1) || sameAddress(address, game.player2)
    }
    return true
  })

  function openLookup() {
    if (!/^\d+$/.test(lookupId) || BigInt(lookupId) < 1n) return
    onOpenGame(BigInt(lookupId))
  }

  const handleCreated = useCallback(() => {
    void refetchCounter()
    void refetchGames()
  }, [refetchCounter, refetchGames])

  return (
    <div className="lobby-layout">
      <section className="lobby-main">
        <div className="lobby-hero">
          <div>
            <span className="eyebrow">实时链上棋局</span>
            <h1>落子即共识。</h1>
            <p>每一步都由合约验证，胜负与押注结算公开可查。</p>
          </div>
          <div className="hero-stat" aria-label={`链上共有 ${gameCounter} 局棋`}>
            <strong>{gameCounter.toString().padStart(2, '0')}</strong>
            <span>链上棋局</span>
          </div>
        </div>

        <div className="lobby-toolbar">
          <div className="segmented" aria-label="筛选棋局">
            {(
              [
                ['open', '等待中'],
                ['active', '对战中'],
                ['mine', '我的棋局'],
                ['all', '全部'],
              ] as const
            ).map(([value, label]) => (
              <button
                key={value}
                type="button"
                className={filter === value ? 'is-active' : ''}
                onClick={() => setFilter(value)}
              >
                {label}
              </button>
            ))}
          </div>

          <div className="lookup-form">
            <label htmlFor="game-lookup">棋局 ID</label>
            <input
              id="game-lookup"
              inputMode="numeric"
              value={lookupId}
              onChange={(event) => setLookupId(event.target.value)}
              onKeyDown={(event) => event.key === 'Enter' && openLookup()}
              placeholder="输入编号"
            />
            <button type="button" onClick={openLookup}>
              查看
            </button>
          </div>
        </div>

        <div className="room-list" aria-live="polite">
          {isCounterLoading || areGamesLoading ? (
            <RoomListSkeleton />
          ) : isCounterError || areGamesError ? (
            <div className="empty-state">
              <div className="empty-board" aria-hidden="true"><i /><i /><i /></div>
              <h2>暂时无法读取链上棋局</h2>
              <p>Monad 公共 RPC 可能繁忙，请稍后重试。</p>
              <button className="button button-secondary retry-button" type="button" onClick={() => void refetchGames()}>
                重新读取
              </button>
            </div>
          ) : filteredGames.length === 0 ? (
            <div className="empty-state">
              <div className="empty-board" aria-hidden="true">
                <i />
                <i />
                <i />
              </div>
              <h2>暂时没有符合条件的棋局</h2>
              <p>{filter === 'open' ? '创建一局，等待另一位棋手加入。' : '切换筛选条件查看其他棋局。'}</p>
            </div>
          ) : (
            filteredGames.map((game) => (
              <RoomRow key={game.id.toString()} game={game} onOpen={onOpenGame} />
            ))
          )}
        </div>
      </section>

      <aside className="lobby-sidebar">
        <CreateGame onCreated={handleCreated} />
        <div className="rules-note">
          <h3>开局规则</h3>
          <dl>
            <div><dt>棋盘</dt><dd>15 × 15</dd></div>
            <div><dt>先手</dt><dd>房主执黑</dd></div>
            <div><dt>胜利</dt><dd>五子连线</dd></div>
            <div><dt>默认回合</dt><dd>5 分钟</dd></div>
          </dl>
        </div>
      </aside>
    </div>
  )
}

function RoomRow({
  game,
  onOpen,
}: {
  game: GameSummary
  onOpen: (gameId: bigint) => void
}) {
  const connection = useConnection()
  const address = connection.addresses?.[0]
  const isMine = sameAddress(address, game.player1) || sameAddress(address, game.player2)
  const canJoin = game.status === 0 && Boolean(address) && !sameAddress(address, game.player1)

  return (
    <article className="room-row">
      <button className="room-id" type="button" onClick={() => onOpen(game.id)}>
        <span>棋局</span>
        <strong>#{game.id.toString().padStart(3, '0')}</strong>
      </button>
      <div className="room-host">
        <span>房主</span>
        <strong>{shortAddress(game.player1, 5)}</strong>
      </div>
      <div className="room-stake">
        <span>每方押注</span>
        <strong>{game.stake === 0n ? '友谊赛' : formatMon(game.stake)}</strong>
      </div>
      <div className="room-moves">
        <span>手数</span>
        <strong>{game.moveCount.toString()}</strong>
      </div>
      <div className={`status-label status-${game.status}`}>{GAME_STATUS[game.status]}</div>
      <button
        className={`button ${canJoin ? 'button-accent' : 'button-secondary'} button-compact`}
        type="button"
        onClick={() => onOpen(game.id)}
      >
        {canJoin ? '加入' : isMine ? '继续' : '查看'}
      </button>
    </article>
  )
}

function CreateGame({ onCreated }: { onCreated: () => void }) {
  const connection = useConnection()
  const address = connection.addresses?.[0]
  const [stake, setStake] = useState('0')
  const [timeout, setTimeoutValue] = useState('300')
  const [hash, setHash] = useState<Hash>()
  const [localError, setLocalError] = useState<string>()
  const { mutateAsync, isPending } = useWriteContract()
  const receipt = useWaitForTransactionReceipt({
    hash,
    chainId: monadTestnet.id,
    query: { enabled: Boolean(hash) },
  })

  useEffect(() => {
    if (receipt.isSuccess) onCreated()
  }, [onCreated, receipt.isSuccess])

  async function createGame() {
    if (!address) {
      setLocalError('请先连接钱包。')
      return
    }
    try {
      setLocalError(undefined)
      setHash(undefined)
      const value = parseEther(stake || '0')
      const timeoutSeconds = BigInt(timeout || '300')
      const transactionHash = await mutateAsync({
        address: GOMOKU_ADDRESS,
        abi: gomokuAbi,
        functionName: 'createGame',
        args: [timeoutSeconds],
        value,
        chainId: monadTestnet.id,
      })
      setHash(transactionHash)
    } catch (error) {
      setLocalError(formatError(error))
    }
  }

  const busy = isPending || receipt.isLoading

  return (
    <section className="create-panel">
      <div className="create-heading">
        <span>新棋局</span>
        <strong>执黑先行</strong>
      </div>

      <div className="field-group">
        <label htmlFor="stake">每方押注</label>
        <div className="input-suffix">
          <input
            id="stake"
            min="0"
            step="0.01"
            type="number"
            value={stake}
            onChange={(event) => setStake(event.target.value)}
          />
          <span>MON</span>
        </div>
        <small>输入 0 创建无押注友谊赛</small>
      </div>

      <div className="field-group">
        <label htmlFor="timeout">每回合时限</label>
        <select
          id="timeout"
          value={timeout}
          onChange={(event) => setTimeoutValue(event.target.value)}
        >
          <option value="60">1 分钟</option>
          <option value="180">3 分钟</option>
          <option value="300">5 分钟</option>
          <option value="600">10 分钟</option>
          <option value="1800">30 分钟</option>
        </select>
      </div>

      <button
        className="button button-accent button-wide"
        type="button"
        disabled={busy || !address}
        onClick={createGame}
      >
        {isPending ? '确认钱包' : receipt.isLoading ? '链上确认中' : '创建棋局'}
      </button>

      {receipt.isSuccess && hash && (
        <a className="transaction-link" href={`${explorerUrl}/tx/${hash}`} target="_blank" rel="noreferrer">
          创建成功，查看交易
        </a>
      )}
      {(localError || receipt.error) && (
        <p className="form-error">{localError ?? formatError(receipt.error)}</p>
      )}
    </section>
  )
}

function GameRoom({ gameId, onBack }: { gameId: bigint; onBack: () => void }) {
  const connection = useConnection()
  const address = connection.addresses?.[0]
  const [now, setNow] = useState(() => Math.floor(Date.now() / 1000))
  const [hash, setHash] = useState<Hash>()
  const [actionLabel, setActionLabel] = useState('')
  const [localError, setLocalError] = useState<string>()
  const [settlement, setSettlement] = useState<Settlement>()
  const [isSettlementLoading, setIsSettlementLoading] = useState(false)
  const { mutateAsync, isPending } = useWriteContract()
  const publicClient = usePublicClient({ chainId: monadTestnet.id })

  const summaryQuery = useReadContract({
    address: GOMOKU_ADDRESS,
    abi: gomokuAbi,
    functionName: 'getGameSummary',
    args: [gameId],
    chainId: monadTestnet.id,
    query: { refetchInterval: 2_500 },
  })
  const boardQuery = useReadContract({
    address: GOMOKU_ADDRESS,
    abi: gomokuAbi,
    functionName: 'getBoard',
    args: [gameId],
    chainId: monadTestnet.id,
    query: { refetchInterval: 2_500 },
  })
  const receipt = useWaitForTransactionReceipt({
    hash,
    chainId: monadTestnet.id,
    query: { enabled: Boolean(hash) },
  })

  const summary = useMemo(() => {
    if (!summaryQuery.data) return undefined
    return toGameSummary(gameId, summaryQuery.data)
  }, [gameId, summaryQuery.data])

  useEffect(() => {
    let cancelled = false

    if (!publicClient || summary?.status !== 2) {
      setSettlement(undefined)
      setIsSettlementLoading(false)
      return
    }

    setIsSettlementLoading(true)
    publicClient
      .getContractEvents({
        address: GOMOKU_ADDRESS,
        abi: gomokuAbi,
        eventName: 'GameFinished',
        args: { gameId },
        fromBlock: GOMOKU_DEPLOYMENT_BLOCK,
        toBlock: 'latest',
      })
      .then((logs) => {
        if (cancelled) return
        const log = logs[logs.length - 1]
        if (log?.args.reward === undefined) return
        setSettlement({
          reward: log.args.reward,
          transactionHash: log.transactionHash,
        })
      })
      .catch(() => {
        if (!cancelled) setSettlement(undefined)
      })
      .finally(() => {
        if (!cancelled) setIsSettlementLoading(false)
      })

    return () => {
      cancelled = true
    }
  }, [gameId, publicClient, summary?.status])

  useEffect(() => {
    const timer = window.setInterval(() => setNow(Math.floor(Date.now() / 1000)), 1_000)
    return () => window.clearInterval(timer)
  }, [])

  useEffect(() => {
    if (!receipt.isSuccess) return
    void summaryQuery.refetch()
    void boardQuery.refetch()
  }, [receipt.isSuccess, summaryQuery.refetch, boardQuery.refetch])

  const refetchGame = () => {
    void summaryQuery.refetch()
    void boardQuery.refetch()
  }

  useWatchContractEvent({
    address: GOMOKU_ADDRESS,
    abi: gomokuAbi,
    eventName: 'MoveMade',
    chainId: monadTestnet.id,
    onLogs: (logs) => {
      if (logs.some((log) => log.args.gameId === gameId)) refetchGame()
    },
  })
  useWatchContractEvent({
    address: GOMOKU_ADDRESS,
    abi: gomokuAbi,
    eventName: 'GameFinished',
    chainId: monadTestnet.id,
    onLogs: (logs) => {
      const log = logs.find((item) => item.args.gameId === gameId)
      if (!log) return
      if (log.args.reward !== undefined) {
        setSettlement({
          reward: log.args.reward,
          transactionHash: log.transactionHash,
        })
      }
      refetchGame()
    },
  })

  async function runAction(
    label: string,
    functionName: 'joinGame' | 'cancelGame' | 'makeMove' | 'claimTimeout' | 'resign',
    args: readonly [bigint] | readonly [bigint, number, number],
    value?: bigint,
  ) {
    if (!address) {
      setLocalError('请先连接钱包。')
      return
    }
    try {
      setActionLabel(label)
      setLocalError(undefined)
      setHash(undefined)
      const transactionHash = await mutateAsync({
        address: GOMOKU_ADDRESS,
        abi: gomokuAbi,
        functionName,
        args,
        value,
        chainId: monadTestnet.id,
      } as Parameters<typeof mutateAsync>[0])
      setHash(transactionHash)
    } catch (error) {
      setLocalError(formatError(error))
    }
  }

  if (summaryQuery.isLoading || boardQuery.isLoading) {
    return <GameSkeleton onBack={onBack} />
  }

  if (summaryQuery.isError || boardQuery.isError) {
    return (
      <section className="not-found">
        <span>RPC ERROR</span>
        <h1>链上数据读取失败</h1>
        <p>Monad 公共 RPC 可能繁忙，请稍后重新读取。</p>
        <div className="not-found-actions">
          <button className="button button-secondary" type="button" onClick={onBack}>返回大厅</button>
          <button className="button button-accent" type="button" onClick={refetchGame}>重新读取</button>
        </div>
      </section>
    )
  }

  if (!summary || summary.player1 === ZERO_ADDRESS) {
    return (
      <section className="not-found">
        <span>#{gameId.toString()}</span>
        <h1>没有找到这局棋</h1>
        <p>检查棋局编号，或返回大厅查看最近创建的房间。</p>
        <button className="button button-secondary" type="button" onClick={onBack}>返回大厅</button>
      </section>
    )
  }

  const board =
    (boardQuery.data as readonly number[] | undefined) ??
    Array.from({ length: 225 }, () => 0)
  const isPlayer1 = sameAddress(address, summary.player1)
  const isPlayer2 = sameAddress(address, summary.player2)
  const isPlayer = isPlayer1 || isPlayer2
  const isMyTurn = sameAddress(address, summary.currentTurn)
  const canJoin = summary.status === 0 && Boolean(address) && !isPlayer1
  const canCancel = summary.status === 0 && isPlayer1
  const deadline = Number(summary.lastMoveTimestamp + summary.timeoutDuration)
  const remaining = Math.max(0, deadline - now)
  const canClaimTimeout = summary.status === 1 && isPlayer && !isMyTurn && remaining === 0
  const transactionBusy = isPending || receipt.isLoading

  const turnCopy = getTurnCopy(summary, address)

  return (
    <div className="game-page">
      <div className="game-topline">
        <button className="back-button" type="button" onClick={onBack}>返回大厅</button>
        <div>
          <span>棋局 #{gameId.toString().padStart(3, '0')}</span>
          <strong>{GAME_STATUS[summary.status]}</strong>
        </div>
        <a href={`${explorerUrl}/address/${GOMOKU_ADDRESS}`} target="_blank" rel="noreferrer">合约记录</a>
      </div>

      <div className="game-layout">
        <section className="board-panel">
          <div className="turn-banner">
            <div>
              <span>{summary.status === 1 ? '当前回合' : '棋局状态'}</span>
              <strong>{turnCopy}</strong>
            </div>
            {summary.status === 1 && (
              <div className={`countdown ${remaining === 0 ? 'is-expired' : ''}`}>
                <span>剩余</span>
                <strong>{formatCountdown(remaining)}</strong>
              </div>
            )}
          </div>

          <GomokuBoard
            board={board}
            disabled={!isMyTurn || summary.status !== 1 || transactionBusy}
            onMove={(x, y) => runAction('落子', 'makeMove', [gameId, x, y])}
          />

          <div className="board-caption">
            <span>第 {summary.moveCount.toString()} 手</span>
            <span>{isPlayer ? (isPlayer1 ? '你执黑棋' : '你执白棋') : '观战模式'}</span>
          </div>
        </section>

        <aside className="game-sidebar">
          <PlayerCard
            color="black"
            label="黑棋"
            address={summary.player1}
            isYou={isPlayer1}
            isTurn={sameAddress(summary.currentTurn, summary.player1) && summary.status === 1}
            isWinner={
              summary.status === 2 &&
              summary.winner !== ZERO_ADDRESS &&
              sameAddress(summary.winner, summary.player1)
            }
          />
          <div className="versus-line"><span>对局</span><strong>{formatMon(summary.stake * 2n)}</strong></div>
          <PlayerCard
            color="white"
            label="白棋"
            address={summary.player2}
            isYou={isPlayer2}
            isTurn={sameAddress(summary.currentTurn, summary.player2) && summary.status === 1}
            isWinner={
              summary.status === 2 &&
              summary.winner !== ZERO_ADDRESS &&
              sameAddress(summary.winner, summary.player2)
            }
          />

          {summary.status === 2 && summary.winner !== ZERO_ADDRESS && (
            <RewardPanel
              winner={summary.winner}
              reward={settlement?.reward}
              transactionHash={settlement?.transactionHash}
              isWinner={sameAddress(address, summary.winner)}
              isLoading={isSettlementLoading}
            />
          )}

          <div className="game-actions">
            {canJoin && (
              <button
                className="button button-accent button-wide"
                type="button"
                disabled={transactionBusy}
                onClick={() => runAction('加入棋局', 'joinGame', [gameId], summary.stake)}
              >
                {transactionBusy ? '交易处理中' : `加入棋局${summary.stake > 0n ? ` (${formatMon(summary.stake)})` : ''}`}
              </button>
            )}
            {canCancel && (
              <button
                className="button button-secondary button-wide"
                type="button"
                disabled={transactionBusy}
                onClick={() => runAction('取消棋局', 'cancelGame', [gameId])}
              >
                取消棋局
              </button>
            )}
            {summary.status === 1 && isPlayer && (
              <>
                {canClaimTimeout && (
                  <button
                    className="button button-accent button-wide"
                    type="button"
                    disabled={transactionBusy}
                    onClick={() => runAction('申请超时胜利', 'claimTimeout', [gameId])}
                  >
                    申请超时胜利
                  </button>
                )}
                <button
                  className="button button-danger button-wide"
                  type="button"
                  disabled={transactionBusy}
                  onClick={() => {
                    if (window.confirm('确定认输吗？该操作会立即结束棋局。')) {
                      void runAction('认输', 'resign', [gameId])
                    }
                  }}
                >
                  认输
                </button>
              </>
            )}
          </div>

          {(isPending || receipt.isLoading || receipt.isSuccess) && (
            <div className={`transaction-state ${receipt.isSuccess ? 'is-success' : ''}`}>
              <span>{receipt.isSuccess ? '交易已确认' : `${actionLabel || '交易'}处理中`}</span>
              {hash && <a href={`${explorerUrl}/tx/${hash}`} target="_blank" rel="noreferrer">查看交易</a>}
            </div>
          )}
          {(localError || receipt.error) && (
            <p className="form-error">{localError ?? formatError(receipt.error)}</p>
          )}

          <div className="game-metadata">
            <div><span>单方押注</span><strong>{formatMon(summary.stake)}</strong></div>
            <div><span>回合时限</span><strong>{Number(summary.timeoutDuration) / 60} 分钟</strong></div>
            <div><span>链上手数</span><strong>{summary.moveCount.toString()} / 225</strong></div>
          </div>
        </aside>
      </div>
    </div>
  )
}

function RewardPanel({
  winner,
  reward,
  transactionHash,
  isWinner,
  isLoading,
}: {
  winner: Address
  reward?: bigint
  transactionHash?: Hash
  isWinner: boolean
  isLoading: boolean
}) {
  return (
    <section className="reward-panel" aria-live="polite">
      <div className="reward-token" aria-hidden="true">MON</div>
      <div className="reward-copy">
        <span>{isWinner ? '你赢得了' : `${shortAddress(winner)} 获得`}</span>
        {isLoading ? (
          <strong className="reward-loading">读取结算金额</strong>
        ) : reward !== undefined ? (
          <strong>+{formatMon(reward, 6)}</strong>
        ) : (
          <strong>奖励已结算</strong>
        )}
        {reward === 0n && <small>本局为无押注友谊赛</small>}
      </div>
      {transactionHash ? (
        <a
          href={`${explorerUrl}/tx/${transactionHash}`}
          target="_blank"
          rel="noreferrer"
        >
          查看到账交易
        </a>
      ) : (
        <a href={`${explorerUrl}/address/${winner}`} target="_blank" rel="noreferrer">
          查看赢家账户
        </a>
      )}
    </section>
  )
}

function GomokuBoard({
  board,
  disabled,
  onMove,
}: {
  board: readonly number[]
  disabled: boolean
  onMove: (x: number, y: number) => void
}) {
  return (
    <div className={`gomoku-board ${disabled ? 'is-disabled' : ''}`} role="grid" aria-label="十五乘十五五子棋棋盘">
      {Array.from({ length: 225 }, (_, index) => {
        const x = index % 15
        const y = Math.floor(index / 15)
        const stone = Number(board[index] ?? 0)
        return (
          <button
            key={index}
            className="board-cell"
            type="button"
            role="gridcell"
            disabled={disabled || stone !== 0}
            aria-label={`${x + 1} 列 ${y + 1} 行${stone === 1 ? '，黑棋' : stone === 2 ? '，白棋' : '，空位'}`}
            onClick={() => onMove(x, y)}
          >
            {stone !== 0 && <span className={`stone stone-${stone}`} />}
          </button>
        )
      })}
    </div>
  )
}

function PlayerCard({
  color,
  label,
  address,
  isYou,
  isTurn,
  isWinner,
}: {
  color: 'black' | 'white'
  label: string
  address: Address
  isYou: boolean
  isTurn: boolean
  isWinner: boolean
}) {
  const waiting = address === ZERO_ADDRESS
  return (
    <div className={`player-card ${isTurn ? 'is-turn' : ''} ${isWinner ? 'is-winner' : ''}`}>
      <span className={`player-stone player-stone-${color}`} />
      <div>
        <span>{label}{isYou ? '，你' : ''}</span>
        <strong>{waiting ? '等待棋手加入' : shortAddress(address, 6)}</strong>
      </div>
      <em>{isWinner ? '胜者' : isTurn ? '落子中' : ''}</em>
    </div>
  )
}

function getTurnCopy(summary: GameSummary, address?: Address) {
  if (summary.status === 0) return '等待另一位棋手'
  if (summary.status === 2) return summary.winner === ZERO_ADDRESS ? '棋局结束' : `${shortAddress(summary.winner)} 获胜`
  if (summary.status === 3) return '棋局已由房主取消'
  if (summary.status === 4) return '棋盘已满，本局和棋'
  if (sameAddress(address, summary.currentTurn)) return '轮到你落子'
  return `等待 ${shortAddress(summary.currentTurn)} 落子`
}

function formatCountdown(seconds: number) {
  const minutes = Math.floor(seconds / 60)
  const remainder = seconds % 60
  return `${String(minutes).padStart(2, '0')}:${String(remainder).padStart(2, '0')}`
}

function RoomListSkeleton() {
  return (
    <div className="skeleton-list" aria-label="正在读取链上棋局">
      {Array.from({ length: 4 }, (_, index) => <div className="skeleton-row" key={index} />)}
    </div>
  )
}

function GameSkeleton({ onBack }: { onBack: () => void }) {
  return (
    <div className="game-page">
      <button className="back-button" type="button" onClick={onBack}>返回大厅</button>
      <div className="game-layout game-skeleton">
        <div className="skeleton-board" />
        <div className="skeleton-side"><i /><i /><i /></div>
      </div>
    </div>
  )
}

export default App
