// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {RealC13Base} from "./QleanBase.sol";

interface ISafeLike {
    function execTransaction(
        address to,
        uint256 value,
        bytes calldata data,
        uint8 operation,
        uint256 safeTxGas,
        uint256 baseGas,
        uint256 gasPrice,
        address gasToken,
        address payable refundReceiver,
        bytes memory signatures
    ) external payable returns (bool success);

    function getTransactionHash(
        address to,
        uint256 value,
        bytes calldata data,
        uint8 operation,
        uint256 safeTxGas,
        uint256 baseGas,
        uint256 gasPrice,
        address gasToken,
        address refundReceiver,
        uint256 nonce
    ) external view returns (bytes32);

    function nonce() external view returns (uint256);
    function VERSION() external view returns (string memory);
    function getOwners() external view returns (address[] memory);
    function getThreshold() external view returns (uint256);
    function isOwner(address owner) external view returns (bool);
}

interface ISafeProxyFactoryLike {
    function createProxyWithNonce(address singleton, bytes memory initializer, uint256 saltNonce)
        external
        returns (address proxy);
}

/// @notice Loads unmodified Safe artifacts (compiled by test/safe/SafeImports*.sol with solc 0.7.6) and
///         packs Safe signatures (contract signatures v = 0 and ECDSA owners) sorted by owner address.
abstract contract SafeHarness is RealC13Base {
    address internal constant SENTINEL = address(0x1);

    struct SigEntry {
        address owner;
        bool isContract;
        bytes data; // contract: approval bytes; EOA: 65-byte r ‖ s ‖ v
    }

    function _safeArtifact(string memory source, string memory name) internal view returns (bytes memory) {
        string[] memory parts = vm.split(source, "/");
        string memory suffix = "";
        for (uint256 k = 1; k <= parts.length; k++) {
            suffix = k == 1 ? parts[parts.length - 1] : string.concat(parts[parts.length - k], "/", suffix);
            string memory path = string.concat("out/", suffix, "/", name, ".json");
            if (!vm.exists(path)) continue;
            string memory json = vm.readFile(path);
            string[] memory target = vm.parseJsonKeys(json, ".metadata.settings.compilationTarget");
            if (target.length == 1 && keccak256(bytes(target[0])) == keccak256(bytes(source))) {
                assertEq(vm.parseJsonString(json, ".metadata.compiler.version"), "0.7.6+commit.7338295f");
                return vm.parseJsonBytes(json, ".bytecode.object");
            }
        }
        revert(string.concat("Safe artifact not found: ", source));
    }

    function _deploy(bytes memory initcode) internal returns (address a) {
        assembly ("memory-safe") {
            a := create(0, add(initcode, 0x20), mload(initcode))
        }
        require(a != address(0), "create failed");
    }

    function _setupData(address[] memory owners, uint256 threshold) internal pure returns (bytes memory) {
        return abi.encodeWithSignature(
            "setup(address[],uint256,address,bytes,address,address,uint256,address)",
            owners,
            threshold,
            address(0),
            "",
            address(0),
            address(0),
            uint256(0),
            address(0)
        );
    }

    /// @dev Insertion sort by owner address (Safe requires strictly ascending owners).
    function _sort(SigEntry[] memory e) internal pure returns (SigEntry[] memory) {
        for (uint256 i = 1; i < e.length; i++) {
            SigEntry memory cur = e[i];
            uint256 j = i;
            while (j > 0 && uint160(e[j - 1].owner) > uint160(cur.owner)) {
                e[j] = e[j - 1];
                j--;
            }
            e[j] = cur;
        }
        return e;
    }

    /// @notice Safe signature blob: 65-byte static entries, then dynamic contract-signature data.
    function _pack(SigEntry[] memory entries) internal pure returns (bytes memory blob) {
        SigEntry[] memory e = _sort(entries);
        bytes memory staticPart;
        bytes memory dynamicPart;
        uint256 offset = 65 * e.length;
        for (uint256 i = 0; i < e.length; i++) {
            if (e[i].isContract) {
                staticPart = abi.encodePacked(
                    staticPart, bytes32(uint256(uint160(e[i].owner))), bytes32(offset + dynamicPart.length), uint8(0)
                );
                dynamicPart = abi.encodePacked(dynamicPart, uint256(e[i].data.length), e[i].data);
            } else {
                require(e[i].data.length == 65, "ECDSA entry");
                staticPart = abi.encodePacked(staticPart, e[i].data);
            }
        }
        blob = abi.encodePacked(staticPart, dynamicPart);
    }

    function _exec(ISafeLike safe, SafeTx memory t, bytes memory sigs) internal returns (bool) {
        return safe.execTransaction(
            t.to, t.value, t.data, t.operation, t.safeTxGas, t.baseGas, t.gasPrice, t.gasToken, payable(t.refundReceiver), sigs
        );
    }

    function _one(SigEntry memory a) internal pure returns (SigEntry[] memory e) {
        e = new SigEntry[](1);
        e[0] = a;
    }

    function _two(SigEntry memory a, SigEntry memory b) internal pure returns (SigEntry[] memory e) {
        e = new SigEntry[](2);
        e[0] = a;
        e[1] = b;
    }
}
