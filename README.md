# EvictionVault Refactor and Critical Mitigation (March 09, 2026)

This repository was refactored from a single-file monolith into a modular Foundry project and hardened against the listed critical issues.

## Project Structure

- `src/EvictionVault.sol` - core vault + multisig + timelock execution logic.
- `src/interfaces/IEvictionVault.sol` - shared transaction struct interface.
- `src/libraries/MerkleProofLib.sol` - Merkle proof processing.
- `src/libraries/SafeTransferLib.sol` - safe ETH transfer helper using `.call`.
- `src/libraries/SignatureVerifier.sol` - signature recovery helper.
- `test/EvictionVault.t.sol` - positive-path security and behavior tests (6 total).
- `script/Deploy.s.sol` - deployment script contract.
- `foundry.toml` - Foundry configuration.

## Critical Vulnerability Mitigations

1. `setMerkleRoot` callable by anyone
- Fixed by restricting `setMerkleRoot` with `onlySelf`.
- Root updates must be proposed/confirmed/executed through multisig + timelock.

2. `emergencyWithdrawAll` public drain
- Fixed by restricting `emergencyWithdrawAll(address recipient)` with `onlySelf` and `paused` requirement.
- Emergency drain can only occur after multisig proposal/confirmation/timelock execution.

3. `pause/unpause` single owner control
- Fixed by restricting `pause()` and `unpause()` with `onlySelf`.
- Pause state changes require multisig consensus and timelocked execution.

4. `receive()` uses `tx.origin`
- Fixed to use `msg.sender` for balance accounting and events.

5. `withdraw` & `claim` use `.transfer`
- Replaced with safe `.call` via `SafeTransferLib.safeTransferETH`.
- Added `nonReentrant` protection on user-withdraw and claim functions.

6. Timelock execution checks
- Timelock is enforced by `executionTime` set when threshold is reached.
- Execution requires:
  - enough confirmations,
  - transaction not executed,
  - non-zero execution time,
  - `block.timestamp >= executionTime`.

## Build and Tests

Compiler in this environment was executed with a local cached `solc` binary:

```bash
forge build --use ~/Library/Caches/hardhat-nodejs/compilers-v2/macosx-amd64/solc-macosx-amd64-v0.8.20+commit.a1b79de6
FOUNDRY_OFFLINE=true forge test --use ~/Library/Caches/hardhat-nodejs/compilers-v2/macosx-amd64/solc-macosx-amd64-v0.8.20+commit.a1b79de6
```

Latest test status:
- 6 passed
- 0 failed

## Deployment

### Option A: `forge create`

```bash
export PRIVATE_KEY=<your_key>
forge create src/EvictionVault.sol:EvictionVault \
  --constructor-args "[0xOwner1,0xOwner2,0xOwner3]" 2 \
  --rpc-url <RPC_URL> \
  --private-key $PRIVATE_KEY \
  --broadcast \
  --use ~/Library/Caches/hardhat-nodejs/compilers-v2/macosx-amd64/solc-macosx-amd64-v0.8.20+commit.a1b79de6
```

### Option B: `forge script`

```bash
export PRIVATE_KEY=<your_key>
forge script script/Deploy.s.sol:DeployEvictionVault \
  --sig "run(address[],uint256)" "[0xOwner1,0xOwner2,0xOwner3]" 2 \
  --rpc-url <RPC_URL> \
  --broadcast \
  --use ~/Library/Caches/hardhat-nodejs/compilers-v2/macosx-amd64/solc-macosx-amd64-v0.8.20+commit.a1b79de6
```

## Contract Verification

```bash
forge verify-contract \
  <DEPLOYED_CONTRACT_ADDRESS> \
  src/EvictionVault.sol:EvictionVault \
  --chain-id <CHAIN_ID> \
  --constructor-args $(cast abi-encode "constructor(address[],uint256)" "[0xOwner1,0xOwner2,0xOwner3]" 2) \
  --etherscan-api-key $ETHERSCAN_API_KEY \
  --watch
```

## Current State

- Monolith removed (`vault.sol` deleted).
- Multi-file architecture implemented.
- Listed critical vulnerabilities mitigated.
- Build successful.
- Positive tests passing.
# EvictionVault
