# DeFi Reactive Leverage Loop

A **Reactive Smart Contract–driven leverage looping system** built on **Sepolia + Reactive VM (LASNA)**.

This project demonstrates how to implement **automated, gas-bounded DeFi strategies** using the Reactive Network — without bots, keepers, cron jobs, or off-chain orchestration.

At a high level:

* **Users opt in once** on Sepolia.
* **Reactive Smart Contracts** listen to on-chain events.
* **Loop execution is automated**, step-by-step, until a stop condition is reached.

This repository is designed as a **hackathon-ready demo** with mocks, a frontend, and clear on-chain traces.

---

##  What this project shows

* Automated leverage looping using **Reactive Smart Contracts (RSCs)**
* Safe, **chunked execution** (1 loop step per reaction)
* No polling, no keepers, no bots
* Clear separation of responsibilities across contracts
* Full Sepolia + LASNA multi-chain architecture

---

##  Architecture overview

**Invariant:**

> **Origin emits truth → Reactive decides → Executor acts → Origin re-emits truth**

### Chains involved

* **Sepolia (Origin + Execution)**

  * User funds
  * Lending, swaps, oracle
  * Actual state changes

* **Reactive VM (LASNA)**

  * Event subscriptions
  * Strategy logic
  * Loop orchestration

---

##  Data flow (step-by-step)

1. **User opts in**

   * Calls `LoopOriginHelper.optIn(...)` on Sepolia
   * Supplies initial collateral
   * Emits `OptedIn(...)`

2. **Reactive picks up OptedIn**

   * `LoopReactive` (on LASNA) receives the event
   * Caches the user strategy (immutable for the run)
   * Requests an initial state snapshot

3. **Origin emits state**

   * `LoopOriginHelper.emitState(user)`
   * Emits `StateUpdated(user, collateral, debt, ltv, liquidity, oraclePrice)`

4. **Reactive evaluates**

   * Checks:

     * Target LTV
     * Stop loss LTV
     * Liquidity constraints
   * Computes safe `borrowAmount` + `minOut`

5. **Executor executes one step**

   * Reactive emits a `Callback`
   * `LoopExecutor.executeStep(...)` runs on Sepolia:

     * Borrow → Swap → Supply
   * Executor calls `origin.emitState(user)`

6. **Loop continues**

   * New `StateUpdated` → Reactive reacts again
   * Repeats until a stop condition is hit

7. **Loop stops**

   * Reactive emits `completeLoop(...)`
   * Strategy is deactivated on origin

---Acceptance note

##  Core components

### `LoopOriginHelper` (Sepolia)

**Role:** Authoritative source of truth

* Holds user strategies
* Supplies collateral
* Emits `OptedIn`
* Emits canonical `StateUpdated`
* Deactivates strategy when loop finishes

Only this contract emits `StateUpdated`.

---

### `LoopExecutor` (Sepolia)

**Role:** Stateless worker

* Executes exactly **one loop step per call**
* Borrow → Swap → Supply
* Never decides strategy logic
* Calls `origin.emitState(user)` after execution

The executor does **not** emit state for Reactive to consume.

---

### `LoopReactive` (Reactive VM / LASNA)

**Role:** Strategy controller

* Subscribes to:

  * `OptedIn`
  * `StateUpdated`
* Caches user strategy
* Evaluates stop conditions
* Emits callbacks to executor

This contract contains **zero protocol state**.

---

##  Repository layout

```
src/
  mocks/
    MockTokens.sol
    MockLendingPool.sol
    MockUniswapPool.sol
    MockOracle.sol

  origin/
    LoopOriginHelper_Fixed.sol

  destination/
    LoopExecutor_Fixed.sol

  reactive/
    LoopReactive_Fixed.sol

script/
  DeployOriginAndExecutor.s.sol
  DeployReactive.s.sol

frontend/
  (Next.js app)
```

---

##  Prerequisites

* Foundry (`forge`, `cast`)
* Node.js + npm (for frontend)
* Sepolia RPC + funded key
* Reactive VM (LASNA) RPC + funded key
* Reactive system contract address (usually `0x...fffFfF`)

---

##  Configuration (.env)

```env
# Sepolia
SEPOLIA_RPC=
SEPOLIA_PRIVATE_KEY=
SEPOLIA_CALLBACK_PROXY=

# Reactive VM
REACTIVE_RPC=
REACTIVE_PRIVATE_KEY=
REACTIVE_SYSTEM_CONTRACT=0x0000000000000000000000000000000000fffFfF

# Filled after Sepolia deploy
LOOP_ORIGIN_HELPER=
LOOP_EXECUTOR=
```

---

##  Build

```bash
forge build
```

---

## Deployment (IMPORTANT: separated per chain)

### 1. Deploy Origin + Executor (Sepolia)

```bash
forge script script/DeployOriginAndExecutor.s.sol \
  --rpc-url $SEPOLIA_RPC \
  --broadcast
```

This deploys:

* Mock tokens & protocols
* `LoopOriginHelper`
* `LoopExecutor`

Save the printed addresses to `.env`.

Fund the executor:

```bash
cast send $LOOP_EXECUTOR \
  --value 0.05ether \
  --rpc-url $SEPOLIA_RPC \
  --private-key $SEPOLIA_PRIVATE_KEY
```

---

### 2. Deploy Reactive controller (LASNA)

```bash
forge script script/DeployReactive.s.sol \
  --rpc-url $REACTIVE_RPC \
  --broadcast
```

This:

* Deploys `LoopReactive`
* Calls `setupSubscriptions()`

Fund Reactive for callbacks:

```bash
cast send $REACTIVE_SYSTEM_CONTRACT \
  "depositTo(address)" $LOOP_REACTIVE \
  --value 0.2ether \
  --rpc-url $REACTIVE_RPC \
  --private-key $REACTIVE_PRIVATE_KEY
```

---

## 🧪 Running the demo

1. User mints mock WETH
2. Approves `LoopOriginHelper`
3. Calls `optIn(...)`
4. Watch the loop execute automatically

Useful commands:

```bash
cast call $LOOP_ORIGIN_HELPER "getUserAccountData(address)" $USER --rpc-url $SEPOLIA_RPC
```

---

##  Frontend (Next.js)

The frontend interacts **only with Sepolia**.

### What the frontend does

* Wallet connect
* Token faucet (mock)
* Strategy configuration
* `approve()` + `optIn()`
* Live status display (poll or events)

### Run frontend

```bash
cd frontend
npm install
npm run dev
```

Environment variables:

```env
NEXT_PUBLIC_SEPOLIA_RPC=
NEXT_PUBLIC_LOOP_ORIGIN_HELPER=
NEXT_PUBLIC_WETH=
NEXT_PUBLIC_USDC=
```

---

##  Safety & constraints

* One loop step per reaction (gas-bounded)
* No user can call executor directly
* No off-chain bots
* Defensive oracle & pool reads

This is a **demo scaffold**, not production-ready DeFi.

---

##  Why this matters

Traditional leverage loops rely on:

* bots
* keepers
* cron jobs

This system proves:

> **On-chain event–driven automation is possible, safe, and composable.**

Reactive Smart Contracts replace bots with **deterministic, inspectable logic**.

---

##  Next steps

* Add Foundry integration tests
* Add liquidation-aware unwind logic
* Replace mocks with real Aave + Uniswap
* Add ZK or account abstraction layers

---

Built for Reactive Network & DeFi hackathons.
