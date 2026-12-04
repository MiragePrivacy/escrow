// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.30;

/// @notice The first eligible delivery block is the block after this escrow was deployed.
/// @dev The existing circuits call their exclusive payment lower bound `bondStartBlock`.
/// The actual reservation block remains separate and the witness must still follow it.
/// Each row's bound rises past the payment cutoff of every lease that ended on it, so
/// a later collector can never claim a payment made under an earlier lease.
abstract contract ZkPaymentWindow {
    uint64 public immutable paymentStartBlock = uint64(block.number);

    // Prefix 0x01 plus the first 128 bits of keccak256("mirage.escrow.payment-floor.v1"),
    // aligned to eight slots. A short literal keeps storage accesses visible to the obfuscator.
    uint256 private constant FLOOR_SLOT = 0x0132eb9536318c73c82b70c5c34211db58;

    struct Floors {
        mapping(uint256 => uint256) rows;
    }

    function _floors() private pure returns (Floors storage state) {
        uint256 slot = FLOOR_SLOT;
        assembly {
            state.slot := slot
        }
    }

    /// @notice Exclusive payment lower bound for the next proof on this row.
    function paymentFloorBlock(uint256 row) public view returns (uint64) {
        uint256 floor = _floors().rows[row];
        return floor > paymentStartBlock ? uint64(floor) : paymentStartBlock;
    }

    function _raisePaymentFloor(uint256 row, uint256 paymentDeadline) internal {
        if (paymentDeadline > _floors().rows[row]) _floors().rows[row] = paymentDeadline;
    }
}
