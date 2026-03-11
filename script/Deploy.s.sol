// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {EvictionVault} from "../src/EvictionVault.sol";

interface Vm {
    function envUint(string calldata name) external returns (uint256);
    function startBroadcast(uint256 privateKey) external;
    function stopBroadcast() external;
}

contract DeployEvictionVault {
    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));

    function run(address[] memory owners, uint256 threshold) external returns (EvictionVault deployed) {
        uint256 deployerKey = vm.envUint("PRIVATE_KEY");
        vm.startBroadcast(deployerKey);
        deployed = new EvictionVault(owners, threshold);
        vm.stopBroadcast();
    }
}
