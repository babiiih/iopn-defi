// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @title MRA Swap - Simple AMM for IOPN/MRA pair
 * @notice Constant product AMM: x * y = k, 0.3% fee
 */
contract MRASwap {
    address public owner;
    address public immutable token; // MRA token address

    uint256 public reserveIOPN;
    uint256 public reserveToken;
    uint256 public totalLiquidity;
    mapping(address => uint256) public liquidity;

    uint256 public constant FEE = 30; // 0.3%
    uint256 public constant FEE_DENOM = 10000;

    event Swap(address indexed user, bool isIOPNToToken, uint256 amountIn, uint256 amountOut);
    event LiquidityAdded(address indexed provider, uint256 iopnAmount, uint256 tokenAmount, uint256 liquidityMinted);
    event LiquidityRemoved(address indexed provider, uint256 iopnAmount, uint256 tokenAmount, uint256 liquidityBurned);

    modifier onlyOwner() {
        require(msg.sender == owner, "Not owner");
        _;
    }

    constructor(address _token) {
        owner = msg.sender;
        token = _token;
    }

    // ERC20 transfer helper
    function _transferToken(address to, uint256 amount) internal {
        (bool success, bytes memory data) = token.call(
            abi.encodeWithSignature("transfer(address,uint256)", to, amount)
        );
        require(success && (data.length == 0 || abi.decode(data, (bool))), "Token transfer failed");
    }

    function _transferTokenFrom(address from, address to, uint256 amount) internal {
        (bool success, bytes memory data) = token.call(
            abi.encodeWithSignature("transferFrom(address,address,uint256)", from, to, amount)
        );
        require(success && (data.length == 0 || abi.decode(data, (bool))), "Token transferFrom failed");
    }

    function addLiquidity(uint256 tokenAmount) external payable {
        require(msg.value > 0, "Must send IOPN");
        require(tokenAmount > 0, "Must send tokens");

        uint256 liqMinted;
        if (totalLiquidity == 0) {
            liqMinted = sqrt(msg.value * tokenAmount);
        } else {
            liqMinted = min(
                (msg.value * totalLiquidity) / reserveIOPN,
                (tokenAmount * totalLiquidity) / reserveToken
            );
        }
        require(liqMinted > 0, "Insufficient liquidity minted");

        _transferTokenFrom(msg.sender, address(this), tokenAmount);
        reserveIOPN += msg.value;
        reserveToken += tokenAmount;
        totalLiquidity += liqMinted;
        liquidity[msg.sender] += liqMinted;

        emit LiquidityAdded(msg.sender, msg.value, tokenAmount, liqMinted);
    }

    function removeLiquidity(uint256 liqAmount) external {
        require(liqAmount > 0, "Must remove liquidity");
        require(liquidity[msg.sender] >= liqAmount, "Insufficient liquidity");

        uint256 iopnOut = (liqAmount * reserveIOPN) / totalLiquidity;
        uint256 tokenOut = (liqAmount * reserveToken) / totalLiquidity;

        liquidity[msg.sender] -= liqAmount;
        totalLiquidity -= liqAmount;
        reserveIOPN -= iopnOut;
        reserveToken -= tokenOut;

        (bool sent, ) = msg.sender.call{value: iopnOut}("");
        require(sent, "IOPN transfer failed");
        _transferToken(msg.sender, tokenOut);

        emit LiquidityRemoved(msg.sender, iopnOut, tokenOut, liqAmount);
    }

    function swapIOPNForToken() external payable {
        require(msg.value > 0, "Must send IOPN");
        require(reserveIOPN > 0 && reserveToken > 0, "Empty pool");

        uint256 amountInFee = msg.value * (FEE_DENOM - FEE);
        uint256 numerator = amountInFee * reserveToken;
        uint256 denominator = (reserveIOPN * FEE_DENOM) + amountInFee;
        uint256 amountOut = numerator / denominator;

        require(amountOut > 0 && amountOut < reserveToken, "Insufficient output");

        reserveIOPN += msg.value;
        reserveToken -= amountOut;
        _transferToken(msg.sender, amountOut);

        emit Swap(msg.sender, true, msg.value, amountOut);
    }

    function swapTokenForIOPN(uint256 tokenAmount) external {
        require(tokenAmount > 0, "Must send tokens");
        require(reserveIOPN > 0 && reserveToken > 0, "Empty pool");

        uint256 amountInFee = tokenAmount * (FEE_DENOM - FEE);
        uint256 numerator = amountInFee * reserveIOPN;
        uint256 denominator = (reserveToken * FEE_DENOM) + amountInFee;
        uint256 amountOut = numerator / denominator;

        require(amountOut > 0 && amountOut < reserveIOPN, "Insufficient output");

        _transferTokenFrom(msg.sender, address(this), tokenAmount);
        reserveToken += tokenAmount;
        reserveIOPN -= amountOut;

        (bool sent, ) = msg.sender.call{value: amountOut}("");
        require(sent, "IOPN transfer failed");

        emit Swap(msg.sender, false, tokenAmount, amountOut);
    }

    function getAmountOut(uint256 amountIn, bool isIOPNToToken) external view returns (uint256) {
        if (reserveIOPN == 0 || reserveToken == 0) return 0;
        uint256 rIn = isIOPNToToken ? reserveIOPN : reserveToken;
        uint256 rOut = isIOPNToToken ? reserveToken : reserveIOPN;
        uint256 amountInFee = amountIn * (FEE_DENOM - FEE);
        uint256 numerator = amountInFee * rOut;
        uint256 denominator = (rIn * FEE_DENOM) + amountInFee;
        return numerator / denominator;
    }

    function sqrt(uint256 x) internal pure returns (uint256 y) {
        uint256 z = (x + 1) / 2;
        y = x;
        while (z < y) { y = z; z = (x / z + z) / 2; }
    }

    function min(uint256 a, uint256 b) internal pure returns (uint256) {
        return a < b ? a : b;
    }

    receive() external payable {}
}
