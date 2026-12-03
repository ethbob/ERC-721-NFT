# Bob Genesis — ERC-721 from scratch

[![Tests](https://github.com/ethbob/erc721-from-scratch/actions/workflows/test.yml/badge.svg)](https://github.com/ethbob/erc721-from-scratch/actions/workflows/test.yml)
![Solidity](https://img.shields.io/badge/Solidity-0.8.24-363636?logo=solidity)
![Foundry](https://img.shields.io/badge/Built%20with-Foundry-FFDB1C)

An NFT collection built on an ERC-721 implementation written **from scratch** — no OpenZeppelin import.
Covers the full [EIP-721](https://eips.ethereum.org/EIPS/eip-721) standard, [ERC-165](https://eips.ethereum.org/EIPS/eip-165)
interface detection and the safe-transfer receiver check, plus a paid public mint with supply and per-wallet limits.

## Features

| | |
|---|---|
| **Full EIP-721** | `balanceOf`, `ownerOf`, `approve`, `setApprovalForAll`, `transferFrom`, both `safeTransferFrom` variants |
| **ERC-165** | `supportsInterface` for ERC-165, ERC-721 and ERC-721 Metadata |
| **Safe transfers** | Contract receivers must return the `onERC721Received` selector; receiver revert reasons bubble up |
| **Metadata** | `tokenURI = baseURI + tokenId`, owner can update `baseURI` |
| **Paid mint** | `0.01 ETH` per token, exact payment, `MAX_SUPPLY = 1000`, `MAX_PER_WALLET = 5` |
| **Burn** | By owner, approved address or operator; burned ids are never re-minted |
| **Treasury** | Owner-only `withdraw` of mint proceeds |
| **EIP-6093 errors** | Standard custom errors (`ERC721NonexistentToken`, `ERC721InsufficientApproval`, …) |

## Design notes

- **One ownership-changing function.** Mint, transfer and burn all go through `_update(to, tokenId, auth)`,
  which also performs the authorization check and clears the single-token approval.
- **Re-entrancy safe mint.** `_safeMint` calls `onERC721Received` on contract minters — an external call.
  `mint()` follows Checks-Effects-Interactions: counters are updated *before* the callbacks, so a
  re-entering contract cannot bypass the wallet limit. Covered by a dedicated attack test.
- **`transferFrom` vs `safeTransferFrom`.** The unsafe variant can lock an NFT in a contract that cannot move it.
  A test demonstrates this, and the safe variant rejects such receivers.
- **Exact payment.** Overpaying reverts instead of silently keeping the change.

## Project structure

```
src/
  interfaces/IERC721.sol   IERC165, IERC721, IERC721Metadata, IERC721Receiver
  ERC721.sol               Abstract from-scratch implementation
  BobNFT.sol               Collection: paid mint, limits, burn, withdraw
test/
  BobNFT.t.sol             49 unit tests + 3 fuzz tests
  BobNFT.invariant.t.sol   Handler-based invariant tests
  mocks/Receivers.sol      Good / wrong-selector / reverting / non-receiver / re-entrant contracts
script/
  Deploy.s.sol             Deployment script
```

## Tests

```
55 passing
  49 unit tests   — every function, revert path and event; receiver edge cases; re-entrancy attack
   3 fuzz tests   — 1,000 runs each: mint quantity, wrong payment, transfer to any EOA
   3 invariants   — 256 runs × 50 random mint / transfer / burn calls:
                    • sum of balances == totalSupply
                    • supply and per-wallet limits always hold
                    • contract ETH == totalMinted × price
```

## Getting started

```bash
curl -L https://foundry.paradigm.xyz | bash && foundryup

git clone --recursive https://github.com/ethbob/erc721-from-scratch.git
cd erc721-from-scratch
forge build
forge test -vv
forge coverage
```

## Deploy

```bash
anvil
BASE_URI="ipfs://<cid>/" forge script script/Deploy.s.sol \
  --rpc-url http://127.0.0.1:8545 --private-key <first Anvil private key> --broadcast
```

Mint with `cast`:

```bash
cast send <NFT> "mint(uint256)" 2 --value 0.02ether --private-key <KEY> --rpc-url http://127.0.0.1:8545
cast call <NFT> "ownerOf(uint256)(address)" 1 --rpc-url http://127.0.0.1:8545
```

## License

MIT
