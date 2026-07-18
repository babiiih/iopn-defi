// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @title MRA Staking - Stake MRA tokens, earn IOPN rewards
 */
contract MRAStaking {
    address public owner;
    address public immutable stakingToken;

    uint256 public totalStaked;
    uint256 public lastRewardBlock;
    uint256 public accRewardPerShare;
    uint256 public constant BLOCKS_PER_YEAR = 6500 * 365;
    uint256 public rewardPerBlock; // set by owner

    mapping(address => uint256) public staked;
    mapping(address => uint256) public rewardDebt;
    mapping(address => uint256) public pendingRewards;

    event Staked(address indexed user, uint256 amount);
    event Unstaked(address indexed user, uint256 amount);
    event RewardsClaimed(address indexed user, uint256 amount);

    modifier onlyOwner() {
        require(msg.sender == owner, "Not owner");
        _;
    }

    constructor(address _stakingToken, uint256 _rewardPerBlock) {
        owner = msg.sender;
        stakingToken = _stakingToken;
        rewardPerBlock = _rewardPerBlock;
        lastRewardBlock = block.number;
    }

    function _transferToken(address to, uint256 amount) internal {
        (bool success, bytes memory data) = stakingToken.call(
            abi.encodeWithSignature("transfer(address,uint256)", to, amount)
        );
        require(success && (data.length == 0 || abi.decode(data, (bool))), "Token transfer failed");
    }

    function _transferTokenFrom(address from, address to, uint256 amount) internal {
        (bool success, bytes memory data) = stakingToken.call(
            abi.encodeWithSignature("transferFrom(address,address,uint256)", from, to, amount)
        );
        require(success && (data.length == 0 || abi.decode(data, (bool))), "Token transferFrom failed");
    }

    function updateRewards() internal {
        if (totalStaked == 0) { lastRewardBlock = block.number; return; }
        uint256 blocks = block.number - lastRewardBlock;
        if (blocks == 0) return;
        uint256 reward = rewardPerBlock * blocks;
        accRewardPerShare += (reward * 1e18) / totalStaked;
        lastRewardBlock = block.number;
    }

    function stake(uint256 amount) external {
        require(amount > 0, "Must stake > 0");
        updateRewards();
        if (staked[msg.sender] > 0) {
            uint256 pending = (staked[msg.sender] * accRewardPerShare) / 1e18 - rewardDebt[msg.sender];
            if (pending > 0) pendingRewards[msg.sender] += pending;
        }
        _transferTokenFrom(msg.sender, address(this), amount);
        staked[msg.sender] += amount;
        totalStaked += amount;
        rewardDebt[msg.sender] = (staked[msg.sender] * accRewardPerShare) / 1e18;
        emit Staked(msg.sender, amount);
    }

    function unstake(uint256 amount) external {
        require(amount > 0, "Must unstake > 0");
        require(staked[msg.sender] >= amount, "Insufficient staked");
        updateRewards();
        uint256 pending = (staked[msg.sender] * accRewardPerShare) / 1e18 - rewardDebt[msg.sender];
        if (pending > 0) pendingRewards[msg.sender] += pending;
        staked[msg.sender] -= amount;
        totalStaked -= amount;
        rewardDebt[msg.sender] = (staked[msg.sender] * accRewardPerShare) / 1e18;
        _transferToken(msg.sender, amount);
        emit Unstaked(msg.sender, amount);
    }

    function claim() external {
        updateRewards();
        uint256 pending = (staked[msg.sender] * accRewardPerShare) / 1e18 - rewardDebt[msg.sender];
        uint256 total = pending + pendingRewards[msg.sender];
        require(total > 0, "No rewards");
        pendingRewards[msg.sender] = 0;
        rewardDebt[msg.sender] = (staked[msg.sender] * accRewardPerShare) / 1e18;
        (bool sent, ) = msg.sender.call{value: total}("");
        require(sent, "IOPN transfer failed");
        emit RewardsClaimed(msg.sender, total);
    }

    function pendingReward(address user) external view returns (uint256) {
        if (totalStaked == 0) return pendingRewards[user];
        uint256 blocks = block.number - lastRewardBlock;
        uint256 accReward = accRewardPerShare + (rewardPerBlock * blocks * 1e18) / totalStaked;
        return (staked[user] * accReward) / 1e18 - rewardDebt[user] + pendingRewards[user];
    }

    function fundRewards() external payable onlyOwner {
        require(msg.value > 0, "Must send IOPN");
    }

    receive() external payable {}
}
