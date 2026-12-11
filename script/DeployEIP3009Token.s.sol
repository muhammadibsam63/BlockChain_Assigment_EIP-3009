// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console} from "forge-std/Script.sol";
import {EIP3009Token} from "../src/EIP3009Token.sol";

contract DeployEIP3009Token is Script {
    function run() external returns (EIP3009Token token) {
        uint256 deployerKey = vm.envUint("PRIVATE_KEY");
        address holder = vm.addr(deployerKey);
        uint256 initialSupply = vm.envOr("INITIAL_SUPPLY", uint256(1_000_000e18));

        vm.startBroadcast(deployerKey);
        token = new EIP3009Token(initialSupply, holder);
        vm.stopBroadcast();

        console.log("EIP3009Token deployed at:", address(token));
        console.log("Initial holder:", holder);
    }
}
