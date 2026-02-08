// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/MerkleAirdrop.sol";

contract MockERC20 {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    function mint(address to, uint256 a) external { balanceOf[to] += a; }
    function approve(address s, uint256 a) external returns (bool) { allowance[msg.sender][s] = a; return true; }
    function transfer(address to, uint256 a) external returns (bool) {
        require(balanceOf[msg.sender] >= a); balanceOf[msg.sender] -= a; balanceOf[to] += a; return true;
    }
    function transferFrom(address f, address t, uint256 a) external returns (bool) {
        require(balanceOf[f] >= a && allowance[f][msg.sender] >= a);
        allowance[f][msg.sender] -= a; balanceOf[f] -= a; balanceOf[t] += a; return true;
    }
}

contract MerkleAirdropTest is Test {
    MerkleAirdrop airdrop;
    MockERC20 token;
    address alice = makeAddr("alice");
    address bob = makeAddr("bob");
    address carol = makeAddr("carol");

    uint256 aliceAmount = 100e18;
    uint256 bobAmount = 200e18;

    // Pre-computed Merkle tree for alice:100e18, bob:200e18
    bytes32 leafAlice;
    bytes32 leafBob;
    bytes32 root;

    function setUp() public {
        token = new MockERC20();

        // Compute leaves (double hash for second preimage resistance)
        leafAlice = keccak256(bytes.concat(keccak256(abi.encode(alice, aliceAmount))));
        leafBob = keccak256(bytes.concat(keccak256(abi.encode(bob, bobAmount))));

        // Compute root
        if (leafAlice <= leafBob) {
            root = keccak256(abi.encodePacked(leafAlice, leafBob));
        } else {
            root = keccak256(abi.encodePacked(leafBob, leafAlice));
        }

        airdrop = new MerkleAirdrop(address(token), root, block.timestamp + 30 days);

        // Fund airdrop contract
        token.mint(address(airdrop), 1000e18);
    }

    function _proofForAlice() internal view returns (bytes32[] memory) {
        bytes32[] memory proof = new bytes32[](1);
        proof[0] = leafBob;
        return proof;
    }

    function _proofForBob() internal view returns (bytes32[] memory) {
        bytes32[] memory proof = new bytes32[](1);
        proof[0] = leafAlice;
        return proof;
    }

    // ─── Constructor ─────────────────────────────────────────────────

    function test_constructor() public view {
        assertEq(address(airdrop.token()), address(token));
        assertEq(airdrop.merkleRoot(), root);
        assertEq(airdrop.owner(), address(this));
        assertTrue(airdrop.deadline() > block.timestamp);
    }

    function test_constructor_zeroToken() public {
        vm.expectRevert("zero token");
        new MerkleAirdrop(address(0), root, block.timestamp + 1);
    }

    function test_constructor_zeroRoot() public {
        vm.expectRevert("zero root");
        new MerkleAirdrop(address(token), bytes32(0), block.timestamp + 1);
    }

    function test_constructor_deadlinePassed() public {
        vm.expectRevert("deadline passed");
        new MerkleAirdrop(address(token), root, block.timestamp);
    }

    // ─── Claim ───────────────────────────────────────────────────────

    function test_claim_alice() public {
        vm.prank(alice);
        airdrop.claim(aliceAmount, _proofForAlice());

        assertEq(token.balanceOf(alice), aliceAmount);
        assertTrue(airdrop.hasClaimed(alice));
        assertEq(airdrop.totalClaimed(), aliceAmount);
    }

    function test_claim_bob() public {
        vm.prank(bob);
        airdrop.claim(bobAmount, _proofForBob());

        assertEq(token.balanceOf(bob), bobAmount);
        assertTrue(airdrop.hasClaimed(bob));
    }

    function test_claim_alreadyClaimed() public {
        vm.prank(alice);
        airdrop.claim(aliceAmount, _proofForAlice());

        vm.prank(alice);
        vm.expectRevert("already claimed");
        airdrop.claim(aliceAmount, _proofForAlice());
    }

    function test_claim_expired() public {
        vm.warp(block.timestamp + 31 days);

        vm.prank(alice);
        vm.expectRevert("claim expired");
        airdrop.claim(aliceAmount, _proofForAlice());
    }

    function test_claim_invalidProof() public {
        vm.prank(carol);
        bytes32[] memory fakeProof = new bytes32[](1);
        fakeProof[0] = bytes32(uint256(123));
        vm.expectRevert("invalid proof");
        airdrop.claim(100e18, fakeProof);
    }

    function test_claim_wrongAmount() public {
        vm.prank(alice);
        vm.expectRevert("invalid proof");
        airdrop.claim(999e18, _proofForAlice());
    }

    function test_claim_wrongPerson() public {
        // Bob tries to claim with alice's proof
        vm.prank(bob);
        vm.expectRevert("invalid proof");
        airdrop.claim(aliceAmount, _proofForAlice());
    }

    // ─── Sweep ───────────────────────────────────────────────────────

    function test_sweep() public {
        vm.warp(block.timestamp + 31 days);

        uint256 balance = token.balanceOf(address(airdrop));
        airdrop.sweep(address(this));

        assertEq(token.balanceOf(address(this)), balance);
        assertEq(token.balanceOf(address(airdrop)), 0);
    }

    function test_sweep_notExpired() public {
        vm.expectRevert("not expired");
        airdrop.sweep(address(this));
    }

    function test_sweep_zeroAddress() public {
        vm.warp(block.timestamp + 31 days);
        vm.expectRevert("zero address");
        airdrop.sweep(address(0));
    }

    function test_sweep_noTokens() public {
        // Claim all first
        vm.prank(alice);
        airdrop.claim(aliceAmount, _proofForAlice());
        vm.prank(bob);
        airdrop.claim(bobAmount, _proofForBob());

        // Sweep the remaining 700e18
        vm.warp(block.timestamp + 31 days);
        airdrop.sweep(address(this));

        // Now try again
        vm.expectRevert("no tokens");
        airdrop.sweep(address(this));
    }

    function test_sweep_notOwner() public {
        vm.warp(block.timestamp + 31 days);
        vm.prank(alice);
        vm.expectRevert("not owner");
        airdrop.sweep(alice);
    }

    // ─── Admin ───────────────────────────────────────────────────────

    function test_setRoot() public {
        bytes32 newRoot = keccak256("new");
        airdrop.setRoot(newRoot);
        assertEq(airdrop.merkleRoot(), newRoot);
    }

    function test_setRoot_zero() public {
        vm.expectRevert("zero root");
        airdrop.setRoot(bytes32(0));
    }

    function test_setRoot_notOwner() public {
        vm.prank(alice);
        vm.expectRevert("not owner");
        airdrop.setRoot(keccak256("new"));
    }

    function test_setDeadline() public {
        uint256 newDl = block.timestamp + 60 days;
        airdrop.setDeadline(newDl);
        assertEq(airdrop.deadline(), newDl);
    }

    function test_setDeadline_passed() public {
        vm.expectRevert("deadline passed");
        airdrop.setDeadline(block.timestamp);
    }

    function test_setDeadline_notOwner() public {
        vm.prank(alice);
        vm.expectRevert("not owner");
        airdrop.setDeadline(block.timestamp + 1);
    }

    function test_transferOwnership() public {
        airdrop.transferOwnership(alice);
        assertEq(airdrop.owner(), alice);
    }

    function test_transferOwnership_zero() public {
        vm.expectRevert("zero address");
        airdrop.transferOwnership(address(0));
    }

    function test_transferOwnership_notOwner() public {
        vm.prank(alice);
        vm.expectRevert("not owner");
        airdrop.transferOwnership(bob);
    }

    // ─── View ────────────────────────────────────────────────────────

    function test_canClaim() public view {
        assertTrue(airdrop.canClaim(alice));
        assertTrue(airdrop.canClaim(bob));
    }

    function test_canClaim_afterClaim() public {
        vm.prank(alice);
        airdrop.claim(aliceAmount, _proofForAlice());
        assertFalse(airdrop.canClaim(alice));
    }

    function test_canClaim_afterDeadline() public {
        vm.warp(block.timestamp + 31 days);
        assertFalse(airdrop.canClaim(alice));
    }

    function test_verify() public view {
        assertTrue(airdrop.verify(alice, aliceAmount, _proofForAlice()));
        assertTrue(airdrop.verify(bob, bobAmount, _proofForBob()));
        assertFalse(airdrop.verify(carol, 100e18, _proofForAlice()));
    }

    function test_bothClaim() public {
        vm.prank(alice);
        airdrop.claim(aliceAmount, _proofForAlice());
        vm.prank(bob);
        airdrop.claim(bobAmount, _proofForBob());

        assertEq(airdrop.totalClaimed(), aliceAmount + bobAmount);
        assertEq(token.balanceOf(alice), aliceAmount);
        assertEq(token.balanceOf(bob), bobAmount);
    }
}
