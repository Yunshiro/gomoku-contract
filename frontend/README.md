# MONOKU Frontend

Monad Testnet 上的全链五子棋前端，使用 React、Vite、wagmi 和 viem。

## 本地开发

```bash
cp .env.example .env.local
npm install
npm run dev
```

默认配置：

- Chain ID: `10143`
- Contract: `0xA063021Fd0C6906C03271AFC41b2286e27db741C`
- RPC: `https://testnet-rpc.monad.xyz`

## 构建

```bash
npm run build
```

浏览器钱包需要切换到 Monad Testnet。合约地址与 RPC 可以在 `.env.local` 中覆盖。
