// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {BobNFT} from "../src/BobNFT.sol";

/// @notice Turns random fuzzer input into valid actions between a few users.
contract Handler is Test {
    BobNFT internal nft;
    address[] public actors;
    uint256 public ghostEthPaid; // ETH paid for mints, tracked independently of the contract

    constructor(BobNFT nft_) {
        nft = nft_;
        actors.push(makeAddr("alice"));
        actors.push(makeAddr("bob"));
        actors.push(makeAddr("carol"));
        actors.push(makeAddr("dave"));
        for (uint256 i; i < actors.length; ++i) {
            vm.deal(actors[i], 100 ether);
        }
    }

    function actorsCount() external view returns (uint256) {
        return actors.length;
    }

    function _actor(uint256 seed) internal view returns (address) {
        return actors[seed % actors.length];
    }

    function mint(uint256 actorSeed, uint256 quantity) external {
        address who = _actor(actorSeed);
        uint256 walletLeft = nft.MAX_PER_WALLET() - nft.mintedBy(who);
        uint256 supplyLeft = nft.MAX_SUPPLY() - nft.totalMinted();
        uint256 maxQ = walletLeft < supplyLeft ? walletLeft : supplyLeft;
        if (maxQ == 0) return;
        quantity = bound(quantity, 1, maxQ);
        uint256 cost = quantity * nft.MINT_PRICE();
        ghostEthPaid += cost;
        vm.prank(who);
        nft.mint{value: cost}(quantity);
    }

    function transfer(uint256 tokenSeed, uint256 toSeed) external {
        uint256 minted = nft.totalMinted();
        if (minted == 0) return;
        uint256 tokenId = bound(tokenSeed, 1, minted);
        address from;
        try nft.ownerOf(tokenId) returns (address o) {
            from = o;
        } catch {
            return; // burned
        }
        vm.prank(from);
        nft.transferFrom(from, _actor(toSeed), tokenId);
    }

    function burn(uint256 tokenSeed) external {
        uint256 minted = nft.totalMinted();
        if (minted == 0) return;
        uint256 tokenId = bound(tokenSeed, 1, minted);
        address holder;
        try nft.ownerOf(tokenId) returns (address o) {
            holder = o;
        } catch {
            return;
        }
        vm.prank(holder);
        nft.burn(tokenId);
    }
}

contract BobNFTInvariantTest is Test {
    BobNFT internal nft;
    Handler internal handler;

    function setUp() public {
        nft = new BobNFT(makeAddr("owner"), "ipfs://x/");
        handler = new Handler(nft);
        targetContract(address(handler));
    }

    /// @notice Every existing token is owned by one of the actors: sum of balances == totalSupply.
    function invariant_BalancesSumToSupply() public view {
        uint256 sum;
        for (uint256 i; i < handler.actorsCount(); ++i) {
            sum += nft.balanceOf(handler.actors(i));
        }
        assertEq(sum, nft.totalSupply());
    }

    /// @notice Limits always hold.
    function invariant_LimitsHold() public view {
        assertLe(nft.totalMinted(), nft.MAX_SUPPLY());
        for (uint256 i; i < handler.actorsCount(); ++i) {
            assertLe(nft.mintedBy(handler.actors(i)), nft.MAX_PER_WALLET());
        }
    }

    /// @notice The contract holds exactly the ETH paid for mints (no withdrawals in this run).
    function invariant_EthAccounting() public view {
        assertEq(address(nft).balance, handler.ghostEthPaid());
        assertEq(address(nft).balance, nft.totalMinted() * nft.MINT_PRICE());
    }
}
