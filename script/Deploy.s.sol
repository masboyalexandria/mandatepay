// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {MandateVault} from "../src/MandateVault.sol";
import {MockUSDC} from "../src/MockUSDC.sol";

/// @notice Deploy MandateVault + MockUSDC to HSK testnet (chain 133).
/// @dev Run: PRIVATE_KEY=<agent-ops-key> forge script script/Deploy.s.sol \
///           --rpc-url hsk_testnet --broadcast
///      The key is read from the environment only — never committed.
contract Deploy is Script {
    function run() external {
        uint256 deployerKey = vm.envUint("PRIVATE_KEY");
        vm.startBroadcast(deployerKey);

        MockUSDC token = new MockUSDC();
        console.log("MockUSDC deployed:", address(token));

        MandateVault vault = new MandateVault(token);
        console.log("MandateVault deployed:", address(vault));

        vm.stopBroadcast();
    }
}
