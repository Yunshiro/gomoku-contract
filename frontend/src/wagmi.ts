import { createConfig, http } from 'wagmi'
import { monadTestnet } from 'wagmi/chains'
import { injected } from 'wagmi/connectors'

export const config = createConfig({
  chains: [monadTestnet],
  connectors: [injected()],
  transports: {
    [monadTestnet.id]: http(
      import.meta.env.VITE_MONAD_RPC_URL ?? 'https://testnet-rpc.monad.xyz',
    ),
  },
})

declare module 'wagmi' {
  interface Register {
    config: typeof config
  }
}
