// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";

import "../src/mocks/MockTokens.sol";
import "../src/mocks/MockOracle.sol";
import "../src/mocks/MockUniswapPool.sol";
import "../src/mocks/MockLendingPool.sol";
import "../src/destination/LoopExecutor.sol";

/// @notice Small helper contract that acts as the callback proxy.
/// LoopExecutor only accepts calls from this address, so tests call through it.
contract CallbackProxy {
    LoopExecutor public target;

    constructor() {}

    // allow test to set the real LoopExecutor after both contracts exist
    function setTarget(address _t) external {
        target = LoopExecutor(payable(_t));
    }

    // wrappers that simply forward calls (msg.sender will be this proxy)
    function callExecute(address user, uint256 borrowAmount, uint256 minCollateralOut) external {
        target.executeStep(user, borrowAmount, minCollateralOut);
    }

    function callSafeUnwind(address user, uint256 wethToWithdraw, uint256 minUsdcOut) external {
        target.safeUnwind(user, wethToWithdraw, minUsdcOut);
    }

    // helper to initialize if you want, not used here
    function callInitialize(
        address reactiveContract,
        address lendingPool,
        address swapRouter,
        address weth,
        address usdc
    ) external {
        target.initialize(reactiveContract, lendingPool, swapRouter, weth, usdc);
    }
}

contract LoopExecutorTest is Test {
    MockWETH weth;
    MockUSDC usdc;
    MockOracle oracle;
    MockUniswapPool pool;
    MockLendingPool lending;
    LoopExecutor executor;
    CallbackProxy proxy;

    address user = address(0xBEEF);
    address deployer; // this test contract (address(this))

    function setUp() public {
        deployer = address(this);

        // Deploy mocks
        weth = new MockWETH();
        usdc = new MockUSDC();
        oracle = new MockOracle();

        // Give test contract extra tokens for setup
        weth.faucet(1000 ether);
        usdc.faucet(1_000_000e6);
        usdc.faucet(1_000_000e6);

        // Deploy Uniswap-like pool & lending
        pool = new MockUniswapPool(address(weth), address(usdc));
        lending = new MockLendingPool(address(weth), address(usdc));

        // Fund lending pool with USDC liquidity (mock pool ledger + token transfer)
        // MockLendingPool.availableLiquidity is already 1_000_000e6 by default,
        // but transfer tokens so transfers succeed when lending.transfer is used.
        usdc.transfer(address(lending), 1_000_000e6);

        // Give Uniswap pool reserves: transfer tokens into pool
        weth.transfer(address(pool), 500 ether);
        usdc.transfer(address(pool), 1_000_000e6);

        // Deploy CallbackProxy then LoopExecutor (proxy address required by constructor)
        proxy = new CallbackProxy();
        executor = new LoopExecutor(address(proxy));

        // Wire proxy -> executor
        proxy.setTarget(address(executor));

        // Initialize executor with protocol addresses
        // reactiveContract param isn't used in tests; pass address(0)
        executor.initialize(address(0), address(lending), address(pool), address(weth), address(usdc));
    }

    function testExecuteStep() public {
        // Setup user: give user collateral in lending pool
        uint256 userInitialCollateral = 5 ether; // 5 WETH
        // test calls lending.supply and transfers WETH from test to pool crediting `user`
        weth.approve(address(lending), userInitialCollateral);
        lending.supply(address(weth), userInitialCollateral, user);

        // Sanity check availableBorrow for user before loop
        (uint256 totalCollateralBefore, , uint256 availBorrowBefore, ) = lending.getUserAccountData(user);
        assertEq(totalCollateralBefore, userInitialCollateral);
        assertGt(availBorrowBefore, 0);

        // Choose borrow amount (50 USDC) - stays within LTV for supplied collateral
        uint256 borrowAmt = 50e6; // 50 USDC (USDC decimals = 6)

        // Compute expected WETH out from pool for the USDC -> WETH swap
        uint256 expectedWethOut = pool.getAmountOut(address(usdc), address(weth), borrowAmt);

        // Call executeStep through proxy (msg.sender == callbackProxy)
        proxy.callExecute(user, borrowAmt, expectedWethOut);

        // After execution: user's debt should equal borrowAmt
        (, uint256 totalDebtAfter, , ) = lending.getUserAccountData(user);
        assertEq(totalDebtAfter, borrowAmt);

        // And user's collateral should have increased by exactly the received WETH
        (uint256 totalCollateralAfter, , , ) = lending.getUserAccountData(user);
        assertEq(totalCollateralAfter, userInitialCollateral + expectedWethOut);

        // Also LoopExecutor should no longer hold WETH/USDC (it transferred WETH to lending)
        // but we can't easily access private balances — a basic sanity: pool reserves changed
        // (the Uniswap mock emits Swap events; we already relied on expectedWethOut).
    }

    function testSafeUnwind() public {
        // Setup user: supply collateral and create a debt for the user
        uint256 userCollateral = 3 ether;
        weth.approve(address(lending), userCollateral);
        lending.supply(address(weth), userCollateral, user);

        // Borrow on behalf of user: pick a valid amount (small)
        uint256 borrowAmt = 100e6; // 100 USDC
        // We need to borrow from the lending pool for the user - borrow(...) requires proper LTV,
        // but calling borrow from this test contract will transfer USDC to the test, while increasing user.debt.
        lending.borrow(address(usdc), borrowAmt, user);

        // Verify user debt recorded
        (, uint256 debtBefore, , ) = lending.getUserAccountData(user);
        assertEq(debtBefore, borrowAmt);

        // Now give the LoopExecutor some WETH collateral (so it can withdraw & swap to USDC)
        uint256 executorCollateral = 2 ether;
        weth.approve(address(lending), executorCollateral);
        // supply on-behalf-of the executor address
        lending.supply(address(weth), executorCollateral, address(executor));

        // Compute how much USDC we expect from swapping executorCollateral WETH
        uint256 expectedUsdcOut = pool.getAmountOut(address(weth), address(usdc), executorCollateral);

        // Sanity: ensure expectedUsdcOut > 0
        assertGt(expectedUsdcOut, 0);

        // Now call safeUnwind via proxy: withdraw executorCollateral, swap to USDC, and repay user
        // minUsdcOut = 0 to not fail slippage;
        proxy.callSafeUnwind(user, executorCollateral, 0);

        // After unwind: user debt should be reduced by up to expectedUsdcOut (repay caps at user's debt)
        (, uint256 debtAfter, , ) = lending.getUserAccountData(user);

        // Because expectedUsdcOut may be > borrowAmt, final debt must be zero (repay up to debt)
        if (expectedUsdcOut >= borrowAmt) {
            assertEq(debtAfter, 0);
        } else {
            assertEq(debtAfter, borrowAmt - expectedUsdcOut);
        }
    }
}
