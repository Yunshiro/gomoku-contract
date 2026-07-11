# MONOKU

运行在 Monad Testnet 上的全链五子棋 PvP 游戏。每一步落子都作为交易提交到链上，由 Solidity 合约完成回合校验、棋盘存储、胜负判断、超时处理与押注结算。

> 落子即共识。每一步都由合约验证，胜负与押注结算公开可查。

## 在线部署

| 项目 | 信息 |
| --- | --- |
| 网络 | Monad Testnet |
| Chain ID | `10143` |
| 合约地址 | [`0xA063021Fd0C6906C03271AFC41b2286e27db741C`](https://testnet.monadexplorer.com/address/0xA063021Fd0C6906C03271AFC41b2286e27db741C) |
| 部署交易 | [`0x392c...43fd`](https://testnet.monadexplorer.com/tx/0x392ccccf1b4aa2d5fb83cdcbdaa59ec52ae9b0b6d0c2f8b1bd90c2ce61bd43fd) |
| 原生代币 | MON |
| RPC | `https://testnet-rpc.monad.xyz` |
| Faucet | [faucet.monad.xyz](https://faucet.monad.xyz) |

## 产品截图

### 链上棋局大厅

玩家可以连接钱包、浏览棋局、按 ID 查询房间，并设置押注金额与回合时限创建新棋局。

![MONOKU 链上棋局大厅](docs/images/monoku-lobby.png)

### 对战与奖励结算

15×15 棋盘实时读取链上状态。获胜后展示实际结算奖励，并可跳转到 Monad 测试网浏览器查看赢家账户或结算交易。

![MONOKU 五子棋对战与奖励结算](docs/images/monoku-game-result.png)

## 核心功能

- 创建棋局：房主设置单方押注和每回合时限，`0 MON` 表示友谊赛。
- 加入棋局：第二位玩家支付相同押注后加入，房主执黑先行。
- 链上落子：合约校验棋局状态、当前回合、坐标范围和落点占用情况。
- 胜负判断：每次落子后，以最新棋子为中心检查横、竖和两条对角线。
- 自动结算：五子连线后立即结束棋局，扣除平台手续费并向赢家发放奖励。
- 和棋退款：棋盘下满且无人获胜时，双方押注原路退回。
- 超时胜利：对手超过设定时间未落子，当前玩家可以申请超时判胜。
- 主动认输：任意参赛玩家可以认输，对手立即获胜。
- 取消房间：无人加入前，房主可以取消棋局并取回押注。
- 实时同步：前端轮询合约状态，并监听 `MoveMade`、`GameFinished` 等链上事件。
- 观战模式：未参赛钱包也可以通过 game ID 查看棋盘和对局状态。
- 奖励展示：从 `GameFinished` 事件读取实际奖励与结算交易哈希。

## 工作原理

```mermaid
sequenceDiagram
    participant A as 玩家 A
    participant UI as React + wagmi
    participant C as Gomoku 合约
    participant B as 玩家 B

    A->>UI: 创建棋局并设置押注
    UI->>C: createGame(timeout)
    B->>UI: 支付相同押注并加入
    UI->>C: joinGame(gameId)
    loop 每个回合
        A->>UI: 选择棋盘坐标
        UI->>C: makeMove(gameId, x, y)
        C->>C: 校验回合并检查五连
        C-->>UI: MoveMade 事件
        B->>UI: 选择棋盘坐标
        UI->>C: makeMove(gameId, x, y)
    end
    C->>C: 判定胜利并结算
    C-->>UI: GameFinished(winner, reward)
```

### 棋盘存储

每局棋盘使用一个长度为 225 的一维数组保存：

```solidity
mapping(uint256 => uint8[225]) private _boards;
```

棋子编码：

- `0`：空位
- `1`：黑棋，`player1`
- `2`：白棋，`player2`

坐标通过下面的公式映射到数组下标：

```solidity
uint256 index = uint256(y) * 15 + uint256(x);
```

合约保存当前棋盘状态和总手数；完整棋谱可以按照 `moveNumber` 从 `MoveMade` 事件重建。

### 对局状态

```text
Waiting -> Playing -> Finished
                   -> Draw
Waiting -> Cancelled
```

| 状态值 | 状态 | 说明 |
| --- | --- | --- |
| `0` | Waiting | 等待第二位玩家加入 |
| `1` | Playing | 棋局进行中 |
| `2` | Finished | 已产生赢家 |
| `3` | Cancelled | 房主在开局前取消 |
| `4` | Draw | 棋盘下满，双方退款 |

## 技术栈

### 智能合约

- Solidity
- Foundry、Forge、Cast
- Monad Testnet
- 原生 MON 押注与结算

### 前端

- React 19
- TypeScript
- Vite
- wagmi 3
- viem 2
- TanStack Query
- 原生 CSS 响应式设计

## 项目结构

```text
gomoku-contract/
├── src/
│   └── Gomoku.sol                 # 五子棋核心合约
├── test/
│   └── Gomoku.t.sol               # Foundry 单元测试与模糊测试
├── script/
│   └── DeployGomoku.s.sol         # Monad 测试网部署脚本
├── broadcast/                     # Foundry 部署记录
├── frontend/
│   ├── src/App.tsx                # 大厅、棋盘和交易交互
│   ├── src/contract.ts            # 合约地址与 ABI
│   ├── src/wagmi.ts               # Monad wagmi 配置
│   └── src/index.css              # 页面设计与响应式样式
├── docs/images/                   # README 产品截图
├── docs/链上五子棋需求清单.md
└── foundry.toml
```

## 快速开始

### 环境要求

- [Foundry](https://getfoundry.sh/)
- Node.js 20 或更高版本
- MetaMask 或其他 EVM 钱包
- Monad Testnet 测试 MON

### 安装合约依赖

```bash
git clone --recurse-submodules <repository-url>
cd gomoku-contract

git submodule update --init --recursive
forge build
forge test
```

### 启动前端

```bash
cd frontend
npm install
cp .env.example .env.local
npm run dev
```

浏览器打开终端输出的本地地址，连接 MetaMask 并切换到 Monad Testnet。

前端默认环境变量：

```env
VITE_GOMOKU_ADDRESS=0xA063021Fd0C6906C03271AFC41b2286e27db741C
VITE_MONAD_RPC_URL=https://testnet-rpc.monad.xyz
```

如果公共 RPC 繁忙，可以在 `.env.local` 中替换为其他 Monad Testnet RPC，然后重启开发服务器。

## 合约开发

### 编译

```bash
forge build
```

### 运行测试

```bash
forge test
```

查看详细调用轨迹：

```bash
forge test -vvv
```

当前测试覆盖创建、加入、取消、落子边界、回合控制、四方向胜负判断、和棋、认输、超时、手续费与奖励结算等核心路径。

### 格式检查

```bash
forge fmt --check
```

## 部署到 Monad Testnet

推荐使用 Foundry 加密 keystore，不要把私钥写入仓库或 `.env`。

### 导入部署账户

```bash
cast wallet import monad-deployer --interactive
```

### 设置手续费接收地址

```bash
export FEE_RECIPIENT=$(cast wallet address --account monad-deployer)
```

### 模拟部署

```bash
forge script script/DeployGomoku.s.sol:DeployGomoku \
  --account monad-deployer \
  --rpc-url https://testnet-rpc.monad.xyz \
  -vvvv
```

### 正式广播

```bash
forge script script/DeployGomoku.s.sol:DeployGomoku \
  --account monad-deployer \
  --rpc-url https://testnet-rpc.monad.xyz \
  --broadcast \
  -vvvv
```

部署记录会保存到：

```text
broadcast/DeployGomoku.s.sol/10143/run-latest.json
```

## 常用合约接口

| 接口 | 作用 |
| --- | --- |
| `createGame(timeoutDuration)` | 创建棋局，`msg.value` 为单方押注 |
| `joinGame(gameId)` | 支付相同押注并加入棋局 |
| `cancelGame(gameId)` | 房主取消尚未开始的棋局 |
| `makeMove(gameId, x, y)` | 在指定坐标落子 |
| `claimTimeout(gameId)` | 对手超时后申请胜利 |
| `resign(gameId)` | 主动认输 |
| `getBoard(gameId)` | 读取完整 15×15 棋盘 |
| `getCell(gameId, x, y)` | 读取单个坐标 |
| `getGameSummary(gameId)` | 读取玩家、押注、状态、回合和时间信息 |

## 事件

| 事件 | 用途 |
| --- | --- |
| `GameCreated` | 大厅发现新房间 |
| `GameJoined` | 对局开始 |
| `MoveMade` | 实时同步棋盘并重建棋谱 |
| `GameFinished` | 获取赢家和实际结算奖励 |
| `GameTimeout` | 记录超时判胜 |
| `GameResigned` | 记录主动认输 |
| `GameDraw` | 记录和棋与退款 |
| `GameCancelled` | 记录房间取消 |

## 安全说明

- 坐标、回合、棋局状态和押注金额均由合约校验。
- 胜负判断只检查最新落子所在的四条线，无需扫描完整棋盘。
- 结算流程在外部转账前更新棋局状态，遵循 checks-effects-interactions。
- 超时使用 `block.timestamp`，默认回合时限为 5 分钟。
- 当前项目尚未经过专业安全审计，仅用于 Monad Testnet、黑客松演示和学习，请勿直接用于真实资产。

## Roadmap

- 会话密钥或智能账户免确认落子
- Pull-payment 奖励领取模式
- 固定每局手续费快照
- 棋谱回放与历史战绩
- 排行榜和 ELO 积分
- 移动端落子反馈与音效

## License

MIT
