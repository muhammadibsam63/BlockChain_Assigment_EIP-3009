// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {EIP3009Token} from "../src/EIP3009Token.sol";

contract EIP3009TokenTest is Test {
    EIP3009Token token;

    uint256 constant ALICE_PK = 0xA11CE;
    uint256 constant BOB_PK = 0xB0B;
    address alice;
    address bob;
    address relayer = makeAddr("relayer");
    address carol = makeAddr("carol");

    uint256 constant INITIAL_SUPPLY = 1_000_000e18;
    uint256 constant AMOUNT = 100e18;

    bytes32 constant TWA_TYPEHASH = keccak256(
        "TransferWithAuthorization(address from,address to,uint256 value,uint256 validAfter,uint256 validBefore,bytes32 nonce)"
    );
    bytes32 constant RWA_TYPEHASH = keccak256(
        "ReceiveWithAuthorization(address from,address to,uint256 value,uint256 validAfter,uint256 validBefore,bytes32 nonce)"
    );
    bytes32 constant CA_TYPEHASH = keccak256("CancelAuthorization(address authorizer,bytes32 nonce)");

    function setUp() public {
        alice = vm.addr(ALICE_PK);
        bob = vm.addr(BOB_PK);
        vm.warp(1_000_000);
        token = new EIP3009Token(INITIAL_SUPPLY, alice);
    }

    // ---------- Helpers ----------

    function _digest(bytes32 structHash) internal view returns (bytes32) {
        bytes32 domainSep = keccak256(
            abi.encode(
                keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
                keccak256(bytes("Nexora USD")),
                keccak256(bytes("1")),
                block.chainid,
                address(token)
            )
        );
        return keccak256(abi.encodePacked("\x19\x01", domainSep, structHash));
    }

    function _signTransfer(
        uint256 pk,
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce
    ) internal view returns (uint8, bytes32, bytes32) {
        bytes32 sh = keccak256(abi.encode(TWA_TYPEHASH, from, to, value, validAfter, validBefore, nonce));
        return vm.sign(pk, _digest(sh));
    }

    function _signReceive(
        uint256 pk,
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce
    ) internal view returns (uint8, bytes32, bytes32) {
        bytes32 sh = keccak256(abi.encode(RWA_TYPEHASH, from, to, value, validAfter, validBefore, nonce));
        return vm.sign(pk, _digest(sh));
    }

    function _signCancel(uint256 pk, address authorizer, bytes32 nonce)
        internal
        view
        returns (uint8, bytes32, bytes32)
    {
        bytes32 sh = keccak256(abi.encode(CA_TYPEHASH, authorizer, nonce));
        return vm.sign(pk, _digest(sh));
    }

    // ---------- Deployment & ERC-20 ----------

    function test_Deployment_NameSymbolDecimals() public view {
        assertEq(token.name(), "Nexora USD");
        assertEq(token.symbol(), "NUSD");
        assertEq(token.decimals(), 18);
    }

    function test_InitialSupply() public view {
        assertEq(token.totalSupply(), INITIAL_SUPPLY);
        assertEq(token.balanceOf(alice), INITIAL_SUPPLY);
    }

    function test_Constructor_RevertsOnZeroHolder() public {
        vm.expectRevert(EIP3009Token.ZeroAddress.selector);
        new EIP3009Token(INITIAL_SUPPLY, address(0));
    }

    function test_NormalTransfer() public {
        vm.prank(alice);
        assertTrue(token.transfer(bob, AMOUNT));
        assertEq(token.balanceOf(bob), AMOUNT);
        assertEq(token.balanceOf(alice), INITIAL_SUPPLY - AMOUNT);
    }

    function test_ApproveAndTransferFrom() public {
        vm.prank(alice);
        token.approve(bob, AMOUNT);
        assertEq(token.allowance(alice, bob), AMOUNT);

        vm.prank(bob);
        token.transferFrom(alice, carol, AMOUNT);
        assertEq(token.balanceOf(carol), AMOUNT);
        assertEq(token.allowance(alice, bob), 0);
    }

    // ---------- transferWithAuthorization ----------

    function test_TransferWithAuthorization_Success() public {
        bytes32 nonce = keccak256("n1");
        uint256 va = block.timestamp - 1;
        uint256 vb = block.timestamp + 1 hours;
        (uint8 v, bytes32 r, bytes32 s) = _signTransfer(ALICE_PK, alice, bob, AMOUNT, va, vb, nonce);

        vm.expectEmit(true, true, false, true, address(token));
        emit EIP3009Token.AuthorizationUsed(alice, nonce);

        vm.prank(relayer);
        token.transferWithAuthorization(alice, bob, AMOUNT, va, vb, nonce, v, r, s);

        assertEq(token.balanceOf(bob), AMOUNT);
        assertTrue(token.authorizationState(alice, nonce));
    }

    function test_TransferWithAuthorization_InvalidSigner() public {
        bytes32 nonce = keccak256("n2");
        uint256 va = block.timestamp - 1;
        uint256 vb = block.timestamp + 1 hours;
        // Bob signs, but Alice is claimed as authorizer
        (uint8 v, bytes32 r, bytes32 s) = _signTransfer(BOB_PK, alice, bob, AMOUNT, va, vb, nonce);

        vm.expectRevert(EIP3009Token.InvalidSignature.selector);
        token.transferWithAuthorization(alice, bob, AMOUNT, va, vb, nonce, v, r, s);
    }

    function test_TransferWithAuthorization_InvalidSignatureBytes() public {
        bytes32 nonce = keccak256("n3");
        uint256 va = block.timestamp - 1;
        uint256 vb = block.timestamp + 1 hours;
        (, bytes32 r, bytes32 s) = _signTransfer(ALICE_PK, alice, bob, AMOUNT, va, vb, nonce);

        vm.expectRevert(EIP3009Token.InvalidSignature.selector);
        token.transferWithAuthorization(alice, bob, AMOUNT, va, vb, nonce, 28, r, s);
    }

    function test_TransferWithAuthorization_TamperedValue() public {
        bytes32 nonce = keccak256("n4");
        uint256 va = block.timestamp - 1;
        uint256 vb = block.timestamp + 1 hours;
        (uint8 v, bytes32 r, bytes32 s) = _signTransfer(ALICE_PK, alice, bob, AMOUNT, va, vb, nonce);

        vm.expectRevert(EIP3009Token.InvalidSignature.selector);
        token.transferWithAuthorization(alice, bob, AMOUNT * 2, va, vb, nonce, v, r, s);
    }

    function test_TransferWithAuthorization_UsedTwice() public {
        bytes32 nonce = keccak256("n5");
        uint256 va = block.timestamp - 1;
        uint256 vb = block.timestamp + 1 hours;
        (uint8 v, bytes32 r, bytes32 s) = _signTransfer(ALICE_PK, alice, bob, AMOUNT, va, vb, nonce);

        token.transferWithAuthorization(alice, bob, AMOUNT, va, vb, nonce, v, r, s);

        vm.expectRevert(EIP3009Token.AuthorizationIsUsed.selector);
        token.transferWithAuthorization(alice, bob, AMOUNT, va, vb, nonce, v, r, s);
    }

    function test_TransferWithAuthorization_BeforeValidAfter() public {
        bytes32 nonce = keccak256("n6");
        uint256 va = block.timestamp + 10;
        uint256 vb = block.timestamp + 1 hours;
        (uint8 v, bytes32 r, bytes32 s) = _signTransfer(ALICE_PK, alice, bob, AMOUNT, va, vb, nonce);

        vm.expectRevert(EIP3009Token.AuthorizationNotYetValid.selector);
        token.transferWithAuthorization(alice, bob, AMOUNT, va, vb, nonce, v, r, s);
    }

    function test_TransferWithAuthorization_AtValidAfter_Reverts() public {
        // Spec: valid only when validAfter < now, so equality is rejected
        bytes32 nonce = keccak256("n6b");
        uint256 va = block.timestamp;
        uint256 vb = block.timestamp + 1 hours;
        (uint8 v, bytes32 r, bytes32 s) = _signTransfer(ALICE_PK, alice, bob, AMOUNT, va, vb, nonce);

        vm.expectRevert(EIP3009Token.AuthorizationNotYetValid.selector);
        token.transferWithAuthorization(alice, bob, AMOUNT, va, vb, nonce, v, r, s);
    }

    function test_TransferWithAuthorization_AfterValidBefore() public {
        bytes32 nonce = keccak256("n7");
        uint256 va = block.timestamp - 1 hours;
        uint256 vb = block.timestamp + 10;
        (uint8 v, bytes32 r, bytes32 s) = _signTransfer(ALICE_PK, alice, bob, AMOUNT, va, vb, nonce);

        vm.warp(vb + 1);
        vm.expectRevert(EIP3009Token.AuthorizationExpired.selector);
        token.transferWithAuthorization(alice, bob, AMOUNT, va, vb, nonce, v, r, s);
    }

    function test_TransferWithAuthorization_InvalidTimeRange() public {
        // validAfter >= validBefore can never be satisfied
        bytes32 nonce = keccak256("n8");
        uint256 va = block.timestamp + 100;
        uint256 vb = block.timestamp + 50;
        (uint8 v, bytes32 r, bytes32 s) = _signTransfer(ALICE_PK, alice, bob, AMOUNT, va, vb, nonce);

        vm.expectRevert(); // NotYetValid or Expired depending on ordering
        token.transferWithAuthorization(alice, bob, AMOUNT, va, vb, nonce, v, r, s);
    }

    function test_TransferWithAuthorization_InsufficientBalance() public {
        bytes32 nonce = keccak256("n9");
        uint256 va = block.timestamp - 1;
        uint256 vb = block.timestamp + 1 hours;
        uint256 tooMuch = INITIAL_SUPPLY + 1;
        (uint8 v, bytes32 r, bytes32 s) = _signTransfer(ALICE_PK, alice, bob, tooMuch, va, vb, nonce);

        vm.expectRevert();
        token.transferWithAuthorization(alice, bob, tooMuch, va, vb, nonce, v, r, s);
    }

    function test_TransferWithAuthorization_ZeroFrom() public {
        bytes32 nonce = keccak256("n10");
        uint256 va = block.timestamp - 1;
        uint256 vb = block.timestamp + 1 hours;
        vm.expectRevert(EIP3009Token.ZeroAddress.selector);
        token.transferWithAuthorization(address(0), bob, AMOUNT, va, vb, nonce, 27, bytes32(0), bytes32(0));
    }

    // ---------- receiveWithAuthorization ----------

    function test_ReceiveWithAuthorization_Success() public {
        bytes32 nonce = keccak256("r1");
        uint256 va = block.timestamp - 1;
        uint256 vb = block.timestamp + 1 hours;
        (uint8 v, bytes32 r, bytes32 s) = _signReceive(ALICE_PK, alice, bob, AMOUNT, va, vb, nonce);

        vm.expectEmit(true, true, false, true, address(token));
        emit EIP3009Token.AuthorizationUsed(alice, nonce);

        vm.prank(bob);
        token.receiveWithAuthorization(alice, bob, AMOUNT, va, vb, nonce, v, r, s);

        assertEq(token.balanceOf(bob), AMOUNT);
        assertTrue(token.authorizationState(alice, nonce));
    }

    function test_ReceiveWithAuthorization_IncorrectRecipient() public {
        bytes32 nonce = keccak256("r2");
        uint256 va = block.timestamp - 1;
        uint256 vb = block.timestamp + 1 hours;
        (uint8 v, bytes32 r, bytes32 s) = _signReceive(ALICE_PK, alice, bob, AMOUNT, va, vb, nonce);

        // Relayer (not the payee) tries to submit: must be rejected
        vm.prank(relayer);
        vm.expectRevert(EIP3009Token.CallerMustBeRecipient.selector);
        token.receiveWithAuthorization(alice, bob, AMOUNT, va, vb, nonce, v, r, s);
    }

    function test_ReceiveWithAuthorization_SignatureForTransferCannotBeReused() public {
        // A transfer-typed signature must not validate as a receive-typed one
        bytes32 nonce = keccak256("r3");
        uint256 va = block.timestamp - 1;
        uint256 vb = block.timestamp + 1 hours;
        (uint8 v, bytes32 r, bytes32 s) = _signTransfer(ALICE_PK, alice, bob, AMOUNT, va, vb, nonce);

        vm.prank(bob);
        vm.expectRevert(EIP3009Token.InvalidSignature.selector);
        token.receiveWithAuthorization(alice, bob, AMOUNT, va, vb, nonce, v, r, s);
    }

    // ---------- cancelAuthorization ----------

    function test_CancelAuthorization_Success() public {
        bytes32 nonce = keccak256("c1");
        (uint8 v, bytes32 r, bytes32 s) = _signCancel(ALICE_PK, alice, nonce);

        vm.expectEmit(true, true, false, true, address(token));
        emit EIP3009Token.AuthorizationCanceled(alice, nonce);

        vm.prank(relayer);
        token.cancelAuthorization(alice, nonce, v, r, s);
        assertTrue(token.authorizationState(alice, nonce));
    }

    function test_CancelAuthorization_InvalidSigner() public {
        bytes32 nonce = keccak256("c2");
        (uint8 v, bytes32 r, bytes32 s) = _signCancel(BOB_PK, alice, nonce);

        vm.expectRevert(EIP3009Token.InvalidSignature.selector);
        token.cancelAuthorization(alice, nonce, v, r, s);
    }

    function test_CancelledAuthorization_CannotBeUsed() public {
        bytes32 nonce = keccak256("c3");
        uint256 va = block.timestamp - 1;
        uint256 vb = block.timestamp + 1 hours;

        (uint8 cv, bytes32 cr, bytes32 cs) = _signCancel(ALICE_PK, alice, nonce);
        token.cancelAuthorization(alice, nonce, cv, cr, cs);

        (uint8 v, bytes32 r, bytes32 s) = _signTransfer(ALICE_PK, alice, bob, AMOUNT, va, vb, nonce);
        vm.expectRevert(EIP3009Token.AuthorizationIsUsed.selector);
        token.transferWithAuthorization(alice, bob, AMOUNT, va, vb, nonce, v, r, s);
    }

    function test_CancelAfterUse_Reverts() public {
        bytes32 nonce = keccak256("c4");
        uint256 va = block.timestamp - 1;
        uint256 vb = block.timestamp + 1 hours;
        (uint8 v, bytes32 r, bytes32 s) = _signTransfer(ALICE_PK, alice, bob, AMOUNT, va, vb, nonce);
        token.transferWithAuthorization(alice, bob, AMOUNT, va, vb, nonce, v, r, s);

        (uint8 cv, bytes32 cr, bytes32 cs) = _signCancel(ALICE_PK, alice, nonce);
        vm.expectRevert(EIP3009Token.AuthorizationIsUsed.selector);
        token.cancelAuthorization(alice, nonce, cv, cr, cs);
    }

    function test_CancelAuthorization_ZeroAuthorizer() public {
        vm.expectRevert(EIP3009Token.ZeroAddress.selector);
        token.cancelAuthorization(address(0), keccak256("c5"), 27, bytes32(0), bytes32(0));
    }

    // ---------- Replay / nonces / domain ----------

    function test_ReplayAttackPrevented_AcrossFunctions() public {
        bytes32 nonce = keccak256("p1");
        uint256 va = block.timestamp - 1;
        uint256 vb = block.timestamp + 1 hours;
        (uint8 v, bytes32 r, bytes32 s) = _signReceive(ALICE_PK, alice, bob, AMOUNT, va, vb, nonce);

        vm.prank(bob);
        token.receiveWithAuthorization(alice, bob, AMOUNT, va, vb, nonce, v, r, s);

        vm.prank(bob);
        vm.expectRevert(EIP3009Token.AuthorizationIsUsed.selector);
        token.receiveWithAuthorization(alice, bob, AMOUNT, va, vb, nonce, v, r, s);
    }

    function test_DifferentNoncesAreIndependent() public {
        uint256 va = block.timestamp - 1;
        uint256 vb = block.timestamp + 1 hours;

        bytes32 n1 = keccak256("d1");
        bytes32 n2 = keccak256("d2");
        (uint8 v1, bytes32 r1, bytes32 s1) = _signTransfer(ALICE_PK, alice, bob, AMOUNT, va, vb, n1);
        (uint8 v2, bytes32 r2, bytes32 s2) = _signTransfer(ALICE_PK, alice, bob, AMOUNT, va, vb, n2);

        token.transferWithAuthorization(alice, bob, AMOUNT, va, vb, n1, v1, r1, s1);
        token.transferWithAuthorization(alice, bob, AMOUNT, va, vb, n2, v2, r2, s2);

        assertEq(token.balanceOf(bob), AMOUNT * 2);
        assertTrue(token.authorizationState(alice, n1));
        assertTrue(token.authorizationState(alice, n2));
    }

    function test_AuthorizationState_DefaultsFalse() public view {
        assertFalse(token.authorizationState(alice, keccak256("unused")));
    }

    function test_DomainSeparation_DifferentChainIdRejects() public {
        bytes32 nonce = keccak256("ds1");
        uint256 va = block.timestamp - 1;
        uint256 vb = block.timestamp + 1 hours;
        (uint8 v, bytes32 r, bytes32 s) = _signTransfer(ALICE_PK, alice, bob, AMOUNT, va, vb, nonce);

        vm.chainId(999);
        vm.expectRevert(EIP3009Token.InvalidSignature.selector);
        token.transferWithAuthorization(alice, bob, AMOUNT, va, vb, nonce, v, r, s);
    }

    function test_DomainSeparation_DifferentContractRejects() public {
        bytes32 nonce = keccak256("ds2");
        uint256 va = block.timestamp - 1;
        uint256 vb = block.timestamp + 1 hours;
        (uint8 v, bytes32 r, bytes32 s) = _signTransfer(ALICE_PK, alice, bob, AMOUNT, va, vb, nonce);

        EIP3009Token other = new EIP3009Token(INITIAL_SUPPLY, alice);
        vm.expectRevert(EIP3009Token.InvalidSignature.selector);
        other.transferWithAuthorization(alice, bob, AMOUNT, va, vb, nonce, v, r, s);
    }
}
