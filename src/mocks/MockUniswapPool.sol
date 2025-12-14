// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";

contract MockUniswapPool {
    address public immutable token0; // WETH
    address public immutable token1; // USDC
    
    uint256 public reserve0 = 500 ether;      // 500 WETH
    uint256 public reserve1 = 1000000e6;      // 1M USDC
    
    event Swap(address indexed user, uint256 amountIn, uint256 amountOut);
    
    constructor(address _token0, address _token1) {
        token0 = _token0;
        token1 = _token1;
    }
    
    function swapExactInput(
        address tokenIn,
        address tokenOut,
        uint256 amountIn,
        uint256 minAmountOut
    ) external returns (uint256 amountOut) {
        require(
            (tokenIn == token0 && tokenOut == token1) ||
            (tokenIn == token1 && tokenOut == token0),
            "Invalid token pair"
        );
        
        amountOut = getAmountOut(tokenIn, tokenOut, amountIn);
        require(amountOut >= minAmountOut, "Slippage exceeded");
        
        IERC20(tokenIn).transferFrom(msg.sender, address(this), amountIn);
        IERC20(tokenOut).transfer(msg.sender, amountOut);

        if (tokenIn == token0) {
            require(amountOut <= reserve1, "Insufficient USDC liquidity");
        } else {
            require(amountOut <= reserve0, "Insufficient WETH liquidity");
        }

        
        // Update reserves
        if (tokenIn == token0) {
            reserve0 += amountIn;
            reserve1 -= amountOut;
        } else {
            reserve1 += amountIn;
            reserve0 -= amountOut;
        }
        
        emit Swap(msg.sender, amountIn, amountOut);
        return amountOut;
    }
    
    function getAmountOut(
        address tokenIn,
        address,
        uint256 amountIn
    ) public view returns (uint256) {
        uint256 amountInWithFee = amountIn * 997; // 0.3% fee
        
        if (tokenIn == token0) {
            // WETH -> USDC
            return (amountInWithFee * reserve1) / (reserve0 * 1000 + amountInWithFee);
        } else {
            // USDC -> WETH
            return (amountInWithFee * reserve0) / (reserve1 * 1000 + amountInWithFee);
        }
    }
    
    // Demo control function
    function setReserves(uint256 _r0, uint256 _r1) external {
        reserve0 = _r0;
        reserve1 = _r1;
    }
}