// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";

contract MockLendingPool {
    struct UserData {
        uint256 collateral; // WETH
        uint256 debt;       // USDC
    }

    uint256 public constant WETH_PRICE = 2000e8; // $2000, 8 decimals
    uint256 public constant MAX_LTV = 7500;       // 75%
    uint256 public constant LIQ_THRESHOLD = 8000; // 80%
    
    mapping(address => UserData) public userData;
    
    address public immutable weth;
    address public immutable usdc;
    
    uint256 public availableLiquidity = 1000000e6; // 1M USDC
    
    event Supply(address indexed user, uint256 amount);
    event Borrow(address indexed user, uint256 amount);
    event Repay(address indexed user, uint256 amount);
    event Withdraw(address indexed user, uint256 amount);
    
    constructor(address _weth, address _usdc) {
        weth = _weth;
        usdc = _usdc;
    }

    function _collateralValueUSD(uint256 wethAmount) internal pure returns (uint256) {
        // WETH has 18 decimals, price has 8 decimals
        return (wethAmount * WETH_PRICE) / 1e18;
    }
    
    function supply(address asset, uint256 amount, address onBehalfOf) external {
        require(asset == weth, "Invalid asset");
        IERC20(asset).transferFrom(msg.sender, address(this), amount);
        userData[onBehalfOf].collateral += amount;
        emit Supply(onBehalfOf, amount);
    }
    
    function borrow(address asset, uint256 amount, address onBehalfOf) external {
        require(asset == usdc, "Invalid asset");

        UserData storage user = userData[onBehalfOf];

        uint256 collateralValue = _collateralValueUSD(user.collateral);
        uint256 maxBorrow = (collateralValue * MAX_LTV) / 10000;

        require(user.debt + amount <= maxBorrow, "Exceeds LTV");
        require(amount <= availableLiquidity, "Insufficient liquidity");

        user.debt += amount;
        availableLiquidity -= amount;

        IERC20(asset).transfer(msg.sender, amount);
        emit Borrow(onBehalfOf, amount);
    }
    
    function repay(address asset, uint256 amount, address onBehalfOf) external returns (uint256) {
        require(asset == usdc, "Invalid asset");
        uint256 repayAmt = amount > userData[onBehalfOf].debt ? userData[onBehalfOf].debt : amount;
        
        IERC20(asset).transferFrom(msg.sender, address(this), repayAmt);
        userData[onBehalfOf].debt -= repayAmt;
        availableLiquidity += repayAmt;
        emit Repay(onBehalfOf, repayAmt);
        return repayAmt;
    }
    
    function withdraw(address asset, uint256 amount, address to) external returns (uint256) {
        require(asset == weth, "Invalid asset");

        UserData storage user = userData[msg.sender];
        uint256 withdrawAmt = amount > user.collateral ? user.collateral : amount;

        uint256 remainingCollateral = user.collateral - withdrawAmt;
        uint256 remainingValue = _collateralValueUSD(remainingCollateral);
        uint256 maxDebtAllowed = (remainingValue * MAX_LTV) / 10000;

        require(user.debt <= maxDebtAllowed, "Would become insolvent");

        user.collateral = remainingCollateral;
        IERC20(asset).transfer(to, withdrawAmt);

        emit Withdraw(msg.sender, withdrawAmt);
        return withdrawAmt;
    }
    
    function getUserAccountData(address userAddr) external view returns (
        uint256 totalCollateral,
        uint256 totalDebt,
        uint256 availableBorrow,
        uint256 currentLTV
    ) {
        UserData memory user = userData[userAddr];

        totalCollateral = user.collateral;
        totalDebt = user.debt;

        if (user.collateral == 0) return (0, totalDebt, 0, 0);

        uint256 collateralValue = _collateralValueUSD(user.collateral);
        uint256 maxBorrow = (collateralValue * MAX_LTV) / 10000;

        availableBorrow = maxBorrow > totalDebt ? maxBorrow - totalDebt : 0;
        currentLTV = (totalDebt * 10000) / collateralValue;
    }
    
    // Demo control function
    function setAvailableLiquidity(uint256 _amount) external {
        availableLiquidity = _amount;
    }
}