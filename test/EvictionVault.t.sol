// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {EvictionVault} from "../src/EvictionVault.sol";

interface Vm {
    function prank(address) external;
    function warp(uint256) external;
    function deal(address who, uint256 newBalance) external;
    function expectRevert(bytes calldata) external;
    function expectRevert(bytes4) external;
    function addr(uint256 privateKey) external returns (address);
}

contract EtherSender {
    function sendTo(address target) external payable {
        (bool ok,) = target.call{value: msg.value}("");
        require(ok, "SEND_FAILED");
    }
}

contract EvictionVaultTest {
    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));

    EvictionVault internal vault;
    address internal owner1;
    address internal owner2;
    address internal owner3;
    address internal user;
    address internal recipient;

    function setUp() public {
        owner1 = vm.addr(1);
        owner2 = vm.addr(2);
        owner3 = vm.addr(3);
        user = vm.addr(4);
        recipient = vm.addr(5);

        address[] memory owners = new address[](3);
        owners[0] = owner1;
        owners[1] = owner2;
        owners[2] = owner3;

        vault = new EvictionVault(owners, 2);

        vm.deal(owner1, 100 ether);
        vm.deal(owner2, 100 ether);
        vm.deal(owner3, 100 ether);
        vm.deal(user, 100 ether);
    }

    function testDepositAndWithdraw() public {
        vm.prank(user);
        vault.deposit{value: 5 ether}();

        require(vault.balances(user) == 5 ether, "deposit balance mismatch");

        vm.prank(user);
        vault.withdraw(2 ether);

        require(vault.balances(user) == 3 ether, "withdraw balance mismatch");
    }

    function testReceiveUsesMsgSenderNotOrigin() public {
        EtherSender sender = new EtherSender();
        vm.deal(address(sender), 10 ether);

        sender.sendTo{value: 1 ether}(address(vault));

        require(vault.balances(address(sender)) == 1 ether, "receiver should credit sender contract");
        require(vault.balances(address(this)) == 0, "origin should not be credited");
    }

    function testMerkleRootCanBeSetViaMultisigAndTimelock() public {
        bytes32 root = keccak256("root-v1");
        bytes memory callData = abi.encodeWithSelector(vault.setMerkleRoot.selector, root);

        uint256 txId = _submitAndConfirm(address(vault), 0, callData);
        _executeAfterTimelock(txId);

        require(vault.merkleRoot() == root, "merkle root not set");
    }

    function testPauseAndEmergencyWithdrawThroughMultisig() public {
        vm.prank(user);
        vault.deposit{value: 3 ether}();

        uint256 pauseTx = _submitAndConfirm(address(vault), 0, abi.encodeWithSelector(vault.pause.selector));
        _executeAfterTimelock(pauseTx);
        require(vault.paused(), "pause failed");

        vm.prank(user);
        vm.expectRevert(EvictionVault.Paused.selector);
        vault.withdraw(1 ether);

        uint256 emergencyTx = _submitAndConfirm(
            address(vault),
            0,
            abi.encodeWithSelector(vault.emergencyWithdrawAll.selector, recipient)
        );
        _executeAfterTimelock(emergencyTx);

        require(address(vault).balance == 0, "vault should be drained to recipient");
        require(recipient.balance == 3 ether, "recipient did not receive funds");
    }

    function testClaimPositivePath() public {
        uint256 amount = 1 ether;
        bytes32 leaf = keccak256(abi.encodePacked(user, amount));

        uint256 rootTx = _submitAndConfirm(
            address(vault),
            0,
            abi.encodeWithSelector(vault.setMerkleRoot.selector, leaf)
        );
        _executeAfterTimelock(rootTx);

        vm.prank(owner1);
        vault.deposit{value: amount}();

        bytes32[] memory proof = new bytes32[](0);
        vm.prank(user);
        vault.claim(proof, amount);

        require(vault.claimed(user), "claim flag not set");
    }

    function testDirectPrivilegedCallsRevert() public {
        vm.prank(owner1);
        vm.expectRevert(EvictionVault.OnlySelf.selector);
        vault.pause();

        vm.prank(owner1);
        vm.expectRevert(EvictionVault.OnlySelf.selector);
        vault.setMerkleRoot(keccak256("bad"));
    }

    function _submitAndConfirm(address to, uint256 value, bytes memory data) internal returns (uint256) {
        vm.prank(owner1);
        uint256 txId = vault.submitTransaction(to, value, data);

        vm.prank(owner2);
        vault.confirmTransaction(txId);

        return txId;
    }

    function _executeAfterTimelock(uint256 txId) internal {
        vm.warp(block.timestamp + vault.TIMELOCK_DURATION());
        vault.executeTransaction(txId);
    }
}
