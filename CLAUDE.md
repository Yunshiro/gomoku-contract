# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project overview

This is a Foundry-based Solidity project. The repository currently contains the default Foundry `Counter` template, but the intended product is an on-chain Gomoku (五子棋) PvP game for the Monad hackathon. See `docs/链上五子棋需求清单.md` for the full requirements: 15×15 board, on-chain move validation, win detection, wagered matches, timeout/resignation handling, and a Next.js + wagmi/viem frontend.

## Common commands

All development uses Foundry. Make sure `forge` is installed and `lib/forge-std` is present (`git submodule update --init --recursive` if not).

- Build contracts: `forge build`
- Build with size output (CI style): `forge build --sizes`
- Run all tests: `forge test`
- Run tests with verbose traces: `forge test -vvv`
- Run a single test contract: `forge test --match-contract CounterTest`
- Run a single test function: `forge test --match-test test_Increment`
- Format code: `forge fmt`
- Check formatting without writing: `forge fmt --check`
- Gas snapshot: `forge snapshot`
- Start local node: `anvil`
- Deploy a script (example): `forge script script/Counter.s.sol:CounterScript --rpc-url <your_rpc_url> --private-key <your_private_key> --broadcast`
- Cast helpers: `cast <subcommand>`

## Architecture and structure

- `foundry.toml`: Standard Foundry config. `src = "src"`, `test = "test"`, `script = "script"`, `libs = ["lib"]`.
- `src/`: Solidity contracts. Currently only `Counter.sol` (template).
- `test/`: Foundry tests using `forge-std/Test.sol`. Currently only `Counter.t.sol` (template).
- `script/`: Foundry deployment scripts using `forge-std/Script.sol`. Currently only `Counter.s.sol` (template).
- `lib/`: Git submodules for dependencies. `forge-std` is the only dependency.
- `docs/`: Product requirements. The Gomoku spec lives here and is the source of truth for the intended contract and frontend behavior.
- `.github/workflows/test.yml`: CI runs `forge fmt --check`, `forge build --sizes`, and `forge test -vvv` on every push/PR.

## Development notes

- The codebase is at template stage. Future work should replace `Counter` with the Gomoku contracts described in `docs/链上五子棋需求清单.md`.
- The requirements doc specifies a compact board representation (e.g., `uint8[225]` or bitmap), four-direction win detection centered on the latest move, a `Waiting → Playing → Finished/Cancelled` state machine, timeout claims, resignation, and wager settlement.
- When adding the real contracts, keep the existing test/script conventions: tests inherit from `Test` and use `setUp()`, scripts inherit from `Script` and use `vm.startBroadcast()` / `vm.stopBroadcast()`.
