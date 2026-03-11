// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

library SafeTransferLib {
    error ETHTransferFailed();

    function safeTransferETH(address to, uint256 amount) internal {
        (bool success,) = payable(to).call{value: amount}("");
        if (!success) revert ETHTransferFailed();
    }
}
