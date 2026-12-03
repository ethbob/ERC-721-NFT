// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {BobNFT} from "../src/BobNFT.sol";

/// @notice Deploys BobNFT with the deployer as owner.
/// BASE_URI env var is optional (e.g. ipfs://<cid>/).
/// Local:   forge script script/Deploy.s.sol --rpc-url http://127.0.0.1:8545 --private-key <anvil key> --broadcast
/// Sepolia: forge script script/Deploy.s.sol --rpc-url $SEPOLIA_RPC_URL --account <keystore name> --broadcast
contract Deploy is Script {
    function run() external returns (BobNFT nft) {
        string memory baseURI = vm.envOr("BASE_URI", string(""));
        vm.startBroadcast();
        nft = new BobNFT(msg.sender, baseURI);
        vm.stopBroadcast();

        console.log("BobNFT deployed at:", address(nft));
        console.log("Owner:", nft.owner());
    }
}
