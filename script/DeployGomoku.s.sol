// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {Script, console2} from "forge-std/Script.sol";

import {Gomoku} from "../src/Gomoku.sol";

contract DeployGomoku is Script {
    function run() external returns (Gomoku gomoku) {
        address feeRecipient = vm.envAddress("FEE_RECIPIENT");

        vm.startBroadcast();
        gomoku = new Gomoku(feeRecipient);
        vm.stopBroadcast();

        console2.log("Gomoku deployed at:", address(gomoku));
        console2.log("Fee recipient:", feeRecipient);
    }
}
