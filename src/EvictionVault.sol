// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IEvictionVault} from "./interfaces/IEvictionVault.sol";
import {MerkleProofLib} from "./libraries/MerkleProofLib.sol";
import {SafeTransferLib} from "./libraries/SafeTransferLib.sol";
import {SignatureVerifier} from "./libraries/SignatureVerifier.sol";

contract EvictionVault is IEvictionVault {
    using MerkleProofLib for bytes32[];

    error NotOwner();
    error InvalidOwners();
    error InvalidThreshold();
    error InvalidAddress();
    error Paused();
    error NotPaused();
    error InsufficientBalance();
    error AlreadyConfirmed();
    error TransactionAlreadyExecuted();
    error TransactionNotReady();
    error TransactionNotFound();
    error InvalidMerkleProof();
    error AlreadyClaimed();
    error OnlySelf();

    uint256 public constant TIMELOCK_DURATION = 1 hours;

    address[] public owners;
    mapping(address => bool) public isOwner;
    uint256 public threshold;

    mapping(uint256 => Transaction) public transactions;
    mapping(uint256 => mapping(address => bool)) public confirmed;
    uint256 public txCount;

    mapping(address => uint256) public balances;
    bytes32 public merkleRoot;
    mapping(address => bool) public claimed;

    uint256 public totalVaultValue;
    bool public paused;

    uint256 private _locked = 1;

    event Deposit(address indexed depositor, uint256 amount);
    event Withdrawal(address indexed withdrawer, uint256 amount);
    event Submission(uint256 indexed txId, address indexed proposer, address to, uint256 value, bytes data);
    event Confirmation(uint256 indexed txId, address indexed owner, uint256 confirmations);
    event Execution(uint256 indexed txId, address indexed executor);
    event MerkleRootSet(bytes32 indexed newRoot);
    event Claim(address indexed claimant, uint256 amount);
    event PausedStateChanged(bool paused);
    event EmergencyWithdrawal(address indexed recipient, uint256 amount);

    modifier onlyOwner() {
        if (!isOwner[msg.sender]) revert NotOwner();
        _;
    }

    modifier onlySelf() {
        if (msg.sender != address(this)) revert OnlySelf();
        _;
    }

    modifier whenNotPaused() {
        if (paused) revert Paused();
        _;
    }

    modifier nonReentrant() {
        require(_locked == 1, "REENTRANCY");
        _locked = 2;
        _;
        _locked = 1;
    }

    constructor(address[] memory _owners, uint256 _threshold) payable {
        if (_owners.length == 0) revert InvalidOwners();
        if (_threshold == 0 || _threshold > _owners.length) revert InvalidThreshold();

        for (uint256 i = 0; i < _owners.length; i++) {
            address owner = _owners[i];
            if (owner == address(0) || isOwner[owner]) revert InvalidAddress();
            isOwner[owner] = true;
            owners.push(owner);
        }

        threshold = _threshold;
        totalVaultValue = msg.value;
    }

    receive() external payable {
        balances[msg.sender] += msg.value;
        totalVaultValue += msg.value;
        emit Deposit(msg.sender, msg.value);
    }

    function deposit() external payable {
        balances[msg.sender] += msg.value;
        totalVaultValue += msg.value;
        emit Deposit(msg.sender, msg.value);
    }

    function withdraw(uint256 amount) external whenNotPaused nonReentrant {
        if (balances[msg.sender] < amount) revert InsufficientBalance();

        balances[msg.sender] -= amount;
        totalVaultValue -= amount;
        SafeTransferLib.safeTransferETH(msg.sender, amount);

        emit Withdrawal(msg.sender, amount);
    }

    function submitTransaction(address to, uint256 value, bytes calldata data) external onlyOwner returns (uint256 id) {
        if (to == address(0)) revert InvalidAddress();

        id = txCount++;
        uint256 executionTime = threshold == 1 ? block.timestamp + TIMELOCK_DURATION : 0;

        transactions[id] = Transaction({
            to: to,
            value: value,
            data: data,
            executed: false,
            confirmations: 1,
            submissionTime: block.timestamp,
            executionTime: executionTime
        });

        confirmed[id][msg.sender] = true;

        emit Submission(id, msg.sender, to, value, data);
        emit Confirmation(id, msg.sender, 1);
    }

    function confirmTransaction(uint256 txId) external onlyOwner {
        Transaction storage txn = transactions[txId];

        if (txId >= txCount) revert TransactionNotFound();
        if (txn.executed) revert TransactionAlreadyExecuted();
        if (confirmed[txId][msg.sender]) revert AlreadyConfirmed();

        confirmed[txId][msg.sender] = true;
        txn.confirmations += 1;

        if (txn.confirmations == threshold && txn.executionTime == 0) {
            txn.executionTime = block.timestamp + TIMELOCK_DURATION;
        }

        emit Confirmation(txId, msg.sender, txn.confirmations);
    }

    function executeTransaction(uint256 txId) external nonReentrant {
        Transaction storage txn = transactions[txId];

        if (txId >= txCount) revert TransactionNotFound();
        if (txn.executed) revert TransactionAlreadyExecuted();
        if (txn.confirmations < threshold) revert TransactionNotReady();
        if (txn.executionTime == 0 || block.timestamp < txn.executionTime) revert TransactionNotReady();

        txn.executed = true;

        (bool success,) = txn.to.call{value: txn.value}(txn.data);
        require(success, "CALL_FAILED");

        emit Execution(txId, msg.sender);
    }

    function setMerkleRoot(bytes32 root) external onlySelf {
        merkleRoot = root;
        emit MerkleRootSet(root);
    }

    function claim(bytes32[] calldata proof, uint256 amount) external whenNotPaused nonReentrant {
        if (claimed[msg.sender]) revert AlreadyClaimed();

        bytes32 leaf = keccak256(abi.encodePacked(msg.sender, amount));
        bytes32 computed = proof.processProof(leaf);
        if (computed != merkleRoot) revert InvalidMerkleProof();

        claimed[msg.sender] = true;
        totalVaultValue -= amount;
        SafeTransferLib.safeTransferETH(msg.sender, amount);

        emit Claim(msg.sender, amount);
    }

    function emergencyWithdrawAll(address recipient) external onlySelf {
        if (!paused) revert NotPaused();
        if (recipient == address(0)) revert InvalidAddress();

        uint256 bal = address(this).balance;
        totalVaultValue = 0;
        SafeTransferLib.safeTransferETH(recipient, bal);

        emit EmergencyWithdrawal(recipient, bal);
    }

    function pause() external onlySelf {
        paused = true;
        emit PausedStateChanged(true);
    }

    function unpause() external onlySelf {
        paused = false;
        emit PausedStateChanged(false);
    }

    function verifySignature(address signer, bytes32 messageHash, bytes memory signature) external pure returns (bool) {
        return SignatureVerifier.recover(messageHash, signature) == signer;
    }

    function getOwners() external view returns (address[] memory) {
        return owners;
    }
}
