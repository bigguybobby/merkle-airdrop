# 🪂 MerkleAirdrop — Gas-Efficient Token Distribution

> Upload a Merkle root, users claim with proof. Supports deadlines, verification, and sweep of unclaimed tokens.

## Features

- **Merkle proof claims** — O(log n) verification, gas-efficient for any number of recipients
- **Double-hash leaves** — second preimage attack resistance
- **Claim deadline** — configurable expiry
- **Sweep** — owner recovers unclaimed tokens after deadline
- **Verify** — on-chain proof verification before claiming
- **Updatable root** — owner can update for new rounds

## Stats

- ✅ **30/30 tests passing**
- ✅ **100% line/statement/function coverage, 94% branch**
- ✅ Slither clean (0 critical/high/medium)

## Deployment

- **Celo Sepolia**: `0x230a20CCe80D9Bd8434E4F1fFe5C6f1B785779c6`

## License

MIT
