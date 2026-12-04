// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.30;

/// @notice The first eligible delivery block is the block after this escrow was deployed.
/// @dev The existing circuits call their exclusive payment lower bound `bondStartBlock`.
/// The actual reservation block remains separate and the witness must still follow it.
/// Each row's bound rises past the payment cutoff of every lease that ended on it, so
/// a later collector can never claim a payment made under an earlier lease.
abstract contract ZkPaymentWindow {
    uint64 public immutable paymentStartBlock = uint64(block.number);

    mapping(uint256 => uint256) private paymentFloors;

    /// @notice Exclusive payment lower bound for the next proof on this row.
    function paymentFloorBlock(uint256 row) public view returns (uint64) {
        uint256 floor = paymentFloors[row];
        return floor > paymentStartBlock ? uint64(floor) : paymentStartBlock;
    }

    function _raisePaymentFloor(uint256 row, uint256 paymentDeadline) internal {
        if (paymentDeadline > paymentFloors[row]) paymentFloors[row] = paymentDeadline;
    }
}
