// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC721Receiver} from "../../src/interfaces/IERC721.sol";
import {BobNFT} from "../../src/BobNFT.sol";

/// @notice Accepts NFTs and remembers the last callback arguments.
contract GoodReceiver is IERC721Receiver {
    address public lastOperator;
    address public lastFrom;
    uint256 public lastTokenId;
    bytes public lastData;

    function onERC721Received(address operator, address from, uint256 tokenId, bytes calldata data)
        external
        returns (bytes4)
    {
        lastOperator = operator;
        lastFrom = from;
        lastTokenId = tokenId;
        lastData = data;
        return IERC721Receiver.onERC721Received.selector;
    }

    /// @dev Lets the receiver mint for itself in tests.
    function mintFrom(BobNFT nft, uint256 quantity) external payable {
        nft.mint{value: msg.value}(quantity);
    }
}

/// @notice Returns the wrong magic value.
contract WrongSelectorReceiver is IERC721Receiver {
    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        return 0xdeadbeef;
    }
}

/// @notice Rejects every NFT with a reason string.
contract RevertingReceiver is IERC721Receiver {
    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        revert("no NFTs please");
    }
}

/// @notice A contract with no onERC721Received at all.
contract NonReceiver {
    function mintFrom(BobNFT nft, uint256 quantity) external payable {
        nft.mint{value: msg.value}(quantity);
    }
}

/// @notice Tries to re-enter mint() from the onERC721Received callback to bypass the wallet limit.
contract ReentrantMinter is IERC721Receiver {
    BobNFT internal nft;
    bool internal attacking;

    constructor(BobNFT nft_) {
        nft = nft_;
    }

    function attack(uint256 quantity) external payable {
        attacking = true;
        nft.mint{value: quantity * nft.MINT_PRICE()}(quantity);
    }

    function onERC721Received(address, address, uint256, bytes calldata) external returns (bytes4) {
        if (attacking) {
            attacking = false; // one re-entry attempt
            nft.mint{value: nft.MINT_PRICE()}(1);
        }
        return IERC721Receiver.onERC721Received.selector;
    }

    receive() external payable {}
}

/// @notice Rejects ETH, used to test a failed withdrawal.
contract EthRejecter {}
