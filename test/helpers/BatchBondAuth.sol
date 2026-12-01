// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.30;

import {Vm} from "forge-std/Test.sol";

// Shared helper for producing one-time blinded-signer bid authorizations in tests.
//
// The signature binds the execution EOA and exact selected rows to one escrow
// and chain through EIP-712. A valid signature recovers to one of the blinded
// signer addresses committed when the batch escrow was deployed.
library BatchBondAuth {
    bytes32 private constant _DOMAIN_TYPEHASH =
        keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)");
    bytes32 private constant _BOND_TYPEHASH =
        keccak256("BatchBondAuth(address bondingExecutor,uint256[] transferIndexes,uint256 gasAdvance)");
    bytes32 private constant _NAME_HASH = keccak256("MirageEscrow");
    bytes32 private constant _VERSION_HASH = keccak256("1");

    // Recomputes the EIP-712 BatchBondAuth digest for `bondingExecutor` + `transferIndexes`
    // bound to `escrow`.
    function digest(address escrow, address bondingExecutor, uint256[] memory transferIndexes)
        internal
        view
        returns (bytes32)
    {
        return digest(escrow, bondingExecutor, transferIndexes, 0);
    }

    function digest(address escrow, address bondingExecutor, uint256[] memory transferIndexes, uint256 gasAdvance)
        internal
        view
        returns (bytes32)
    {
        bytes32 domainSeparator =
            keccak256(abi.encode(_DOMAIN_TYPEHASH, _NAME_HASH, _VERSION_HASH, block.chainid, escrow));
        bytes32 structHash = keccak256(
            abi.encode(_BOND_TYPEHASH, bondingExecutor, keccak256(abi.encodePacked(transferIndexes)), gasAdvance)
        );
        return keccak256(abi.encodePacked("\x19\x01", domainSeparator, structHash));
    }

    // Signs the digest with one derived blinded key. The matching signer can
    // authorize exactly one accepted bid in the target escrow.
    function sign(Vm vm, uint256 signerKey, address escrow, address bondingExecutor, uint256[] memory transferIndexes)
        internal
        view
        returns (bytes memory)
    {
        return sign(vm, signerKey, escrow, bondingExecutor, transferIndexes, 0);
    }

    function sign(
        Vm vm,
        uint256 signerKey,
        address escrow,
        address bondingExecutor,
        uint256[] memory transferIndexes,
        uint256 gasAdvance
    ) internal view returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(
            signerKey, digest(escrow, bondingExecutor, transferIndexes, gasAdvance)
        );
        return abi.encodePacked(r, s, v);
    }

    function signPartial(
        Vm vm,
        uint256 signerKey,
        address escrow,
        address bidder,
        uint256[] memory requested,
        uint256 advance,
        uint256 minAwardWeight
    ) internal view returns (bytes memory) {
        bytes32 domain = keccak256(abi.encode(_DOMAIN_TYPEHASH, _NAME_HASH, _VERSION_HASH, block.chainid, escrow));
        bytes32 typeHash = keccak256(
            "BatchPartialBondAuth(address bondingExecutor,uint256[] transferIndexes,uint256 gasAdvance,uint256 minAwardWeight)"
        );
        bytes32 request =
            keccak256(abi.encode(typeHash, bidder, keccak256(abi.encodePacked(requested)), advance, minAwardWeight));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(signerKey, keccak256(abi.encodePacked("\x19\x01", domain, request)));
        return abi.encodePacked(r, s, v);
    }
}
