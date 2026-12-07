# Mirage Escrow Contracts

This repository contains the open-source Solidity escrow contracts used by Mirage for proof-based, non-custodial payment settlement.

For the full protocol model, product flow, Nomad node documentation, and Azoth documentation, see [docs.mirageprivacy.com](https://docs.mirageprivacy.com).

## High-level model

Mirage separates a private payment into offchain coordination and onchain settlement. A user deploys and funds a temporary escrow for a specific recipient, amount, asset, reward, and execution authorization.

Execution is coordinated through a reservation-style auction system. Nomad nodes inspect encrypted requests offchain and reserve a request for a short time when they are confident they can fulfill it. During that reservation window, the node sends the requested transfer from its own liquidity, then claims reimbursement by submitting an onchain proof.

The current settlement path verifies a Groth16 proof before releasing reimbursement and rewards. Nomad builds the proof offchain from Ethereum transaction or receipt data. The contract reconstructs the expected public inputs from its own state and a recent witness block. The proof binds delivery to the intent commitment while keeping the receipt, transaction index, and exact delivery block out of the collection call. Onchain deposits, recipient payments, and reimbursements remain visible.

## Contracts

### `EscrowBase.sol`

Shared base for single-transfer escrows. It handles deployer controls, cancellation, blinded-signer authorization, EIP-712 `BondAuth` validation, short-lived reservation locks, and recent block header checks.

### `EscrowNativeZK.sol`

Single native-ETH escrow. It verifies a Groth16 proof of both transaction and successful receipt inclusion at the same index. The circuit checks the transaction’s `to` and `value` against the committed payment. `EscrowNative.sol` contains the earlier plaintext path.

### `EscrowERC20.sol`

Single ERC-20 escrow. It verifies a Groth16 proof that a successful receipt contains the matching ERC-20 `Transfer(address,address,uint256)` log.

### ERC-3009 USDC funding

The `erc20_3009` and `batch_zk_3009` deployment artifacts accept a one-time USDC receive authorization. Append `abi.encode(token, validAfter, validBefore, nonce, v, r, s)` to the complete, canonical constructor arguments. The field types are `(address,uint256,uint256,bytes32,uint8,bytes32,bytes32)`. Batch offsets keep their original values. The USDC token verifies the deployer’s signature for the predicted escrow address and exact total USDC deposit, including any reward denominated in USDC. Each other ERC-20 deposit uses its allowance and native ETH uses `msg.value`. Ordinary deployment uses the existing `erc20` or `batch_zk` artifact.

### `EscrowBatchZK.sol`

ZK batch settlement uses one native or ERC-20 Groth16 proof per row, submitted
through `collectRows`. It reuses `EscrowBatch` reservations, weighted rewards,
partial collection, cancellation, and failed-payout claims. Constructor rows
contain `(asset, amount, valueWeight, intentCommitment)` plus shared
`instanceDomain` and `requestHash`; recipients are not stored. The inherited
`expectedTransfers` recipient field is a fixed placeholder, not a settlement
recipient. The inherited plaintext `collect` always reverts.

Each statement binds its row index, commitment, principal payout, collector,
lease attempt, payment block bounds, and witness block. Rewards remain in the
existing separate asset-weighted accounting. Each bid holds its rows under the
reservation lease described below. Clients and Nomad reject identical settlement rows; the circuit still
relies on the existing policy against overlapping identical live intents.

The verifier libraries are generated from the pinned single-row verifier
exports by `scripts/batch_verifiers.py`. `make artifacts` regenerates them and
writes `batch_zk_deployment.hex` and `batch_zk_runtime.hex`. The existing circuits
and setup keys are unchanged. Real native, nonzero-row ERC-20, and mixed-proof
collection tests live in `test/EscrowBatchZK.t.sol`.

### Reservation leases

Funding does not start a clock. Each bond or bid starts its own lease:

| Escrow | Payment must land | Lease (collect, block bonds and cancel) |
| --- | --- | --- |
| Single (`EscrowBase`) | `PAYMENT_WINDOW_BLOCKS` = 75 blocks after the bond (`executionDeadline`) | `BOND_DURATION_BLOCKS` = 150 blocks after the bond |
| `EscrowBatchZK` bid | `BOND_BLOCKS` = 75 blocks after the bid (`bondBlockDeadlines`) | `LEASE_DURATION` = 30 minutes after the bid |
| `EscrowBatch` bid | n/a | `BID_DURATION` = 5 minutes after the bid |

While a lease is live, new bonds (or bids on its rows) and `cancelAndWithdraw`
revert. When it expires without a collection, its unfinished rows are released:
anyone may bond again, or the deployer may cancel. There is no limit on how many
leases an escrow goes through.

The ZK circuits authenticate the payment cutoff as `bondDeadline` and an exclusive
lower bound as `bondStartBlock`. `paymentStartBlock()` returns the deployment
block, and `paymentFloorBlock(row)` the lower bound a proof for that row must use:
the deployment block, raised to the payment cutoff of every lease that ended on
the row. A payment made under an expired lease therefore can never be claimed by
a later one, while a payment that a reorg moves ahead of its own reservation
remains provable. Single escrows use row 0. The reservation block is still
reported by `bondStartBlock()` and the batch bid's `startBlock`, and the witness
block must follow it.

### `EscrowBatch.sol`

Batch reservation and payout implementation reused by the ZK batch escrow. It also contains the earlier plaintext collection path. A bidder uses a constructor-approved, one-time blinded signer to reserve selected rows without collateral. Each proved row settles permanently and receives principal reimbursement plus a value-weighted reward share. For ZK batches, unfinished rows stay reserved until the bid's lease expires.

New batch deployments also support partial awards for races between executors. The original `bid` requires every signed row to remain available. With `bidAvailable(transferIndexes, gasAdvance, minAwardWeight, signature)`, the bidder authorizes the full ordered candidate list and accepts all its currently available rows in that order. Completed or actively reserved rows are skipped. Invalid or duplicate candidates reject the request. An empty award, an award below the signed minimum, or an advance above its ceiling reverts without consuming the signer.

`previewAvailableBid(transferIndexes)` returns the available indexes, their combined value weight and the current advance ceiling. The ceiling is `min(remainingGasAdvance(), floor(maxGasAdvance × awardedWeight / currentValueWeight))`. A successful award advances exactly the signed amount from the reward balance. The EIP-712 type is `BatchPartialBondAuth(address bondingExecutor,uint256[] transferIndexes,uint256 gasAdvance,uint256 minAwardWeight)` in the same escrow domain as an exact bid. The preview can change before inclusion. Compute payments from the mined bid's `bidTransferCount` and `bidTransferIndex` and verify row ownership before sending recipient funds. Existing deployments continue to use their original bid interface.

### Proof libraries

- `BlockHeaderParser.sol` reads block numbers and trie roots from Ethereum headers.
- `MPTVerifier.sol` verifies transaction and receipt trie inclusion.
- `ReceiptValidator.sol` validates receipt status, ERC-20 transfer logs, and native transfer fields.
- `RLPParser.sol` provides low-level RLP helpers.
- `utils/ECDSA.sol` recovers `BondAuth` / `BatchBondAuth` signers.

## Dependency graph

```mermaid
graph TD
    EscrowNative --> EscrowBase
    EscrowERC20 --> EscrowBase
    EscrowBase --> BlockHeaderParser
    EscrowBase --> ECDSA
    EscrowNative --> MPTVerifier
    EscrowNative --> ReceiptValidator
    EscrowERC20 --> Verifier
    EscrowERC20 --> StatementHash
    EscrowNativeZK --> EscrowBase
    EscrowNativeZK --> NativeVerifier
    EscrowNativeZK --> StatementHash
    EscrowBatchZK --> EscrowBatch
    EscrowBatchZK --> StatementHash
    EscrowBatchZK --> BatchVerifier
    EscrowBatchZK --> BatchNativeVerifier
    EscrowBatch --> RequestWindow
    EscrowBase --> RequestWindow
    EscrowBatch --> BlockHeaderParser
    EscrowBatch --> MPTVerifier
    EscrowBatch --> ReceiptValidator
    BlockHeaderParser --> RLPParser
    MPTVerifier --> RLPParser
    ReceiptValidator --> RLPParser
```

## Azoth bytecode camouflage

This repo is the canonical source for the escrow logic. The normal build pipeline compiles these contracts with Foundry, then `make artifacts` regenerates the pinned bytecode files in `artifacts/` for:

- `EscrowERC20`
- `EscrowNativeZK` and the earlier `EscrowNative`
- `EscrowBatchZK` and the earlier `EscrowBatch`

CI includes a bytecode guard so source changes that affect compiled output must update the pinned artifacts in the same change.

Azoth sits on top of this canonical bytecode. Deployment tooling can take the open-source escrow bytecode, run it through Azoth with deterministic variation parameters, and produce a contract variant that behaves like the original escrow but has a different bytecode-level shape. That variation makes matching one known contract a less useful way to identify other Mirage escrows. Observers can still look for shared patterns in the bytecode or how the contract is used. The Groth16 proof protects payment evidence independently.

Because Azoth is deterministic, the verification path is reproducible:

1. Start from the open-source escrow source in this repository.
2. Compile it with the documented build settings.
3. Regenerate or inspect the canonical bytecode artifact.
4. Run the pinned Azoth revision with the original seed and transform settings.
5. Compare the resulting deployment bytecode with the prefix of the contract creation transaction’s input. The constructor arguments follow that prefix.

If the bytecode matches, a user, Nomad executor, auditor, or third party can verify that the deployed contract is a valid Mirage escrow variant. This makes verification trustless: both the escrow contracts and Azoth are open source, and neither side needs to rely on a private registry or opaque build service to know what code they are interacting with.

## Development

Run tests:

```sh
nix develop -c forge test
```

When using Foundry 1.10 outside the pinned shell, preserve the test suite's
CREATE/EOA nonce assumptions with `forge test --no-dynamic-test-linking --no-isolate`.

Regenerate bytecode artifacts after any contract change that affects compiled output:

```sh
nix develop -c ./scripts/update_artifacts.sh
```

Use the environment pinned by `flake.lock`, as CI does. The EVM target is explicitly
set to Prague in `foundry.toml`; a different Foundry or Solidity build can still
change generated bytecode. Preserve the source revision and build settings used
for historical deployments when verifying their bytecode.

The pinned Azoth revision rejects constructor-only data after the embedded runtime.
Artifact generation checks this boundary and the EIP-170 size limit with normal
compiler optimizations.
