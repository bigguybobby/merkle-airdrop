// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title MerkleAirdrop — Gas-efficient token distribution via Merkle proofs
/// @notice Upload a Merkle root, users claim with proof. Supports deadlines and sweeping.
interface IERC20 {
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
}

contract MerkleAirdrop {
    address public owner;
    IERC20 public immutable token;
    bytes32 public merkleRoot;
    uint256 public deadline;
    uint256 public totalClaimed;

    mapping(address => bool) public hasClaimed;

    event Claimed(address indexed account, uint256 amount);
    event RootUpdated(bytes32 oldRoot, bytes32 newRoot);
    event Swept(address indexed to, uint256 amount);
    event DeadlineUpdated(uint256 deadline);
    event OwnerTransferred(address indexed oldOwner, address indexed newOwner);

    modifier onlyOwner() {
        require(msg.sender == owner, "not owner");
        _;
    }

    constructor(address _token, bytes32 _merkleRoot, uint256 _deadline) {
        require(_token != address(0), "zero token");
        require(_merkleRoot != bytes32(0), "zero root");
        require(_deadline > block.timestamp, "deadline passed");

        token = IERC20(_token);
        merkleRoot = _merkleRoot;
        deadline = _deadline;
        owner = msg.sender;
    }

    function claim(uint256 _amount, bytes32[] calldata _proof) external {
        require(block.timestamp <= deadline, "claim expired");
        require(!hasClaimed[msg.sender], "already claimed");

        bytes32 leaf = keccak256(bytes.concat(keccak256(abi.encode(msg.sender, _amount))));
        require(_verify(_proof, leaf), "invalid proof");

        hasClaimed[msg.sender] = true;
        totalClaimed += _amount;

        require(token.transfer(msg.sender, _amount), "transfer failed");
        emit Claimed(msg.sender, _amount);
    }

    function sweep(address _to) external onlyOwner {
        require(block.timestamp > deadline, "not expired");
        require(_to != address(0), "zero address");

        uint256 balance = token.balanceOf(address(this));
        require(balance > 0, "no tokens");

        require(token.transfer(_to, balance), "transfer failed");
        emit Swept(_to, balance);
    }

    function setRoot(bytes32 _root) external onlyOwner {
        require(_root != bytes32(0), "zero root");
        emit RootUpdated(merkleRoot, _root);
        merkleRoot = _root;
    }

    function setDeadline(uint256 _deadline) external onlyOwner {
        require(_deadline > block.timestamp, "deadline passed");
        deadline = _deadline;
        emit DeadlineUpdated(_deadline);
    }

    function transferOwnership(address _newOwner) external onlyOwner {
        require(_newOwner != address(0), "zero address");
        emit OwnerTransferred(owner, _newOwner);
        owner = _newOwner;
    }

    // ─── Internal ────────────────────────────────────────────────────

    function _verify(bytes32[] calldata _proof, bytes32 _leaf) internal view returns (bool) {
        bytes32 hash = _leaf;
        for (uint256 i; i < _proof.length; i++) {
            bytes32 proofElement = _proof[i];
            if (hash <= proofElement) {
                hash = keccak256(abi.encodePacked(hash, proofElement));
            } else {
                hash = keccak256(abi.encodePacked(proofElement, hash));
            }
        }
        return hash == merkleRoot;
    }

    // ─── View ────────────────────────────────────────────────────────

    function canClaim(address _account) external view returns (bool) {
        return !hasClaimed[_account] && block.timestamp <= deadline;
    }

    function verify(address _account, uint256 _amount, bytes32[] calldata _proof) external view returns (bool) {
        bytes32 leaf = keccak256(bytes.concat(keccak256(abi.encode(_account, _amount))));
        return _verify(_proof, leaf);
    }
}
