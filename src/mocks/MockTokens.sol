// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract MockWETH is ERC20 {
    constructor() ERC20("Wrapped Ether", "WETH") {}

    function faucet(uint256 amount) external {
        require(amount <= 1000 ether, "Too much");
        _mint(msg.sender, amount);
    }
}

contract MockUSDC is ERC20 {
    constructor() ERC20("USD Coin", "USDC") {}

    function faucet(uint256 amount) external {
        require(amount <= 1_000_000e6, "Too much");
        _mint(msg.sender, amount);
    }
    
    function decimals() public pure override returns (uint8) {
        return 6;
    }
}