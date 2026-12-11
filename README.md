# Nexora USD (NUSD): EIP-3009 Implementation

> **Not audited.** This project is for education and testing. Do not use in production without a professional security audit.

## What is EIP-3009?

EIP-3009 ("Transfer With Authorization") lets a token holder sign an off-chain message that authorizes a transfer. Anyone can later submit that signature on-chain, and the transfer executes without the holder paying gas.

## Why gasless transfers are useful

The token holder signs for free. A relayer pays gas and submits the transaction. This enables fee sponsorship, meta-transactions, and smoother onboarding.

## How signed authorizations work

1. The holder builds an EIP-712 typed message (from, to, value, validAfter, validBefore, nonce).
2. The holder signs it with their private key. No transaction is sent.
3. A relayer calls the contract with the signature.
4. The contract recovers the signer, checks it matches `from`, and performs the transfer.

## Functions

- **`transferWithAuthorization`**: Anyone may submit a valid signed transfer.
- **`receiveWithAuthorization`**: Only the recipient (`to`) may submit. This prevents front-running of payments.
- **`cancelAuthorization`**: The authorizer signs a cancel message to invalidate an unused nonce.
- **`authorizationState(authorizer, nonce)`**: Returns `true` if the nonce was used or canceled.

## Core concepts

- **EIP-712 domain separation**: Signatures are bound to the token name, version, chain ID, and contract address, so they cannot be replayed on other chains or contracts.
- **Authorization nonces**: Each `bytes32` nonce is single-use per authorizer.
- **`validAfter` / `validBefore`**: An authorization is valid only when `validAfter < block.timestamp < validBefore`.
- **Relayer role**: Any address can relay. Relayers pay gas but cannot change the signed parameters.

## Security considerations

- Nonces are tracked per authorizer, and each is consumed once, whether used or canceled.
- Signatures use OpenZeppelin `ECDSA.tryRecover`, which rejects malleable high-`s` signatures.
- Checks-effects-interactions: state is written before the token transfer.
- Use `receiveWithAuthorization` for payments to avoid front-running.
- Generate nonces randomly and never reuse them.

## Installation

```bash
curl -L https://foundry.paradigm.xyz | bash
foundryup
forge install foundry-rs/forge-std --no-commit
forge install OpenZeppelin/openzeppelin-contracts --no-commit
cp .env.example .env   # then fill in values
```

## Build and test

```bash
forge fmt
forge build
forge test -vvv
```

## Deployment

Local Anvil:

```bash
anvil
source .env
forge script script/DeployEIP3009Token.s.sol --rpc-url anvil --broadcast
```

Ethereum Sepolia:

```bash
source .env
forge script script/DeployEIP3009Token.s.sol --rpc-url sepolia --broadcast --verify
```

## Flow

```
Token Holder → Signs Authorization → Relayer Submits Transaction → Contract Verifies Signature → ERC-20 Transfer Executes
```

## Example authorization flow

1. Alice signs a `TransferWithAuthorization` for 100 NUSD to Bob, valid for one hour, with a random nonce.
2. Alice sends the signature to a relayer off-chain.
3. The relayer calls `transferWithAuthorization`. The contract verifies the signature and time window, marks the nonce used, and transfers tokens.
4. A second submission with the same nonce reverts.

## Project structure

```
src/EIP3009Token.sol
test/EIP3009TokenTest.t.sol
script/DeployEIP3009Token.s.sol
foundry.toml  .env.example  .gitignore  README.md  LICENSE
```

## Verification status

Pending. Run `forge build` and `forge test -vvv` locally to verify. These results have not been observed in this environment.
