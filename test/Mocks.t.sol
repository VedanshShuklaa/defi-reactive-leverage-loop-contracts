// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";

import "../src/mocks/MockTokens.sol";
import "../src/mocks/MockOracle.sol";
import "../src/mocks/MockUniswapPool.sol";
import "../src/mocks/MockLendingPool.sol";

contract MocksTest is Test {
    MockWETH weth;
    MockUSDC usdc;
    MockOracle oracle;
    MockUniswapPool pool;
    MockLendingPool lending;

    address alice = address(0xABCD);

    function setUp() public {
        // Deploy tokens & mocks — test contract receives initial mints
        weth = new MockWETH();
        usdc = new MockUSDC();
        oracle = new MockOracle();

        vm.startPrank(alice);
        weth.faucet(100 ether);
        vm.stopPrank();

        weth.faucet(100 ether);

        usdc.faucet(1_000_000e6);
        usdc.faucet(1_000_000e6);

        // Deploy Uniswap-like pool with WETH/USDC reserves
        pool = new MockUniswapPool(address(weth), address(usdc));

        // Deploy lending pool with same token addresses
        lending = new MockLendingPool(address(weth), address(usdc));

        usdc.transfer(address(lending), 1_000_000e6);

        // Give Uniswap pool reserves
        weth.faucet(1000 ether);
        weth.transfer(address(pool), 500 ether);

        usdc.faucet(1_000_000e6);
        usdc.transfer(address(pool), 1_000_000e6);

    }

    /* ===========================
       Token / Oracle sanity tests
       =========================== */

    function testMockTokensAndOracle() public {
        // WETH minted to this contract in constructor; check balances exist
        assertGt(weth.balanceOf(address(this)), 0);

        // USDC decimals must be 6
        assertEq(usdc.decimals(), 6);

        // Oracle initial price matches contract default (2000e8)
        uint256 p = oracle.getPrice();
        assertEq(p, 2000e8);

        // Changing price should emit and update
        oracle.setPrice(2500e8);
        assertEq(oracle.getPrice(), 2500e8);
    }

    /* ===========================
       Uniswap-like pool tests
       =========================== */

    function testUniswapSwapWethToUsdc() public {
        // Arrange: give test contract 10 WETH, approve pool
        uint256 inAmount = 1 ether;
        weth.approve(address(pool), inAmount);

        uint256 usdcBefore = usdc.balanceOf(address(this));
        uint256 reserve0Before = pool.reserve0();
        uint256 reserve1Before = pool.reserve1();

        // Compute expected output using pool's view
        uint256 expectedOut = pool.getAmountOut(address(weth), address(usdc), inAmount);

        // Do swap
        uint256 out = pool.swapExactInput(address(weth), address(usdc), inAmount, 0);

        // Assertions
        assertEq(out, expectedOut);
        assertEq(usdc.balanceOf(address(this)), usdcBefore + out);

        // Reserves updated accordingly
        assertEq(pool.reserve0(), reserve0Before + inAmount);
        assertEq(pool.reserve1(), reserve1Before - out);
    }

    function testUniswapSlippageProtection() public {
        uint256 inAmount = 1 ether;
        weth.approve(address(pool), inAmount);

        uint256 expectedOut = pool.getAmountOut(address(weth), address(usdc), inAmount);

        // Intentionally require more than possible to trigger revert
        vm.expectRevert("Slippage exceeded");
        pool.swapExactInput(address(weth), address(usdc), inAmount, expectedOut + 1);
    }

    function testUniswapSwapUsdcToWeth() public {
        // Arrange: send some USDC to this contract, approve pool
        uint256 usdcIn = 1000 * 10**6;
        // ensure this contract has USDC - constructor minted to this contract
        usdc.approve(address(pool), usdcIn);

        uint256 wethBefore = weth.balanceOf(address(this));
        uint256 expectedOut = pool.getAmountOut(address(usdc), address(weth), usdcIn);

        uint256 out = pool.swapExactInput(address(usdc), address(weth), usdcIn, 0);

        assertEq(out, expectedOut);
        assertEq(weth.balanceOf(address(this)), wethBefore + out);
    }

    /* ===========================
       Lending pool tests (main flows)
       =========================== */

    function testLendingSupplyBorrowRepayWithdrawFlow() public {
        // Give test contract 5 WETH and 200k USDC (both minted in constructors)
        uint256 supplyAmt = 5 ether;
        // Approve and supply on behalf of this contract
        weth.approve(address(lending), supplyAmt);
        lending.supply(address(weth), supplyAmt, address(this));

        // Confirm collateral recorded
        (uint256 totalCollateral,,uint256 availableBorrow,) = lending.getUserAccountData(address(this));
        assertEq(totalCollateral, supplyAmt);
        // availableBorrow should be > 0 after supplying collateral
        assertGt(availableBorrow, 0);

        // Attempting to borrow more than availableBorrow should revert
        vm.expectRevert("Exceeds LTV");
        // borrow amount intentionally larger than availableBorrow (add 1)
        lending.borrow(address(usdc), availableBorrow + 1, address(this));

        // Borrow a valid amount: pick min(availableBorrow, availableLiquidity)
        uint256 borrowAmt = availableBorrow;
        if (borrowAmt > lending.availableLiquidity()) {
            borrowAmt = lending.availableLiquidity();
        }

        // Approve pool to transfer USDC? Not needed for borrow (pool sends USDC)
        uint256 usdcBalanceBefore = usdc.balanceOf(address(this));
        lending.borrow(address(usdc), borrowAmt, address(this));
        assertEq(usdc.balanceOf(address(this)), usdcBalanceBefore + borrowAmt);

        // Check debt recorded and liquidity updated
        (, uint256 totalDebt, uint256 availableBorrowAfter, ) = lending.getUserAccountData(address(this));
        assertEq(totalDebt, borrowAmt);
        assertLt(availableBorrowAfter, availableBorrow); // available borrow decreased

        // Repay part of the debt
        uint256 repayAmt = borrowAmt / 2;
        // approve pool to pull USDC
        usdc.approve(address(lending), repayAmt);
        uint256 returned = lending.repay(address(usdc), repayAmt, address(this));
        assertEq(returned, repayAmt);

        // Verify debt decreased
        (, uint256 debtAfterRepay,,) = lending.getUserAccountData(address(this));
        assertEq(debtAfterRepay, borrowAmt - repayAmt);

        // Withdraw a small amount that remains safe
        uint256 withdrawAmt = 1 ether;
        weth.approve(address(lending), 0); // nothing for withdraw; withdraw transfers from user
        uint256 preWethBalance = weth.balanceOf(address(this));
        uint256 actualWithdrawn = lending.withdraw(address(weth), withdrawAmt, address(this));
        assertEq(actualWithdrawn, withdrawAmt);
        assertEq(weth.balanceOf(address(this)), preWethBalance + withdrawAmt);

        // Attempt to withdraw too much so that it would break LTV -> expect revert
        // compute current availableBorrow and debt to determine insolvency withdrawal attempt
        (uint256 collAfter,, ,) = lending.getUserAccountData(address(this));
        uint256 currentDebt = debtAfterRepay;
        // Try to withdraw all remaining collateral (likely causes revert)
        vm.expectRevert("Would become insolvent");
        lending.withdraw(address(weth), collAfter, address(this));
    }

    function testBorrowFailsIfInsufficientLiquidity() public {
        // supply small collateral for a user and then drain liquidity to fsrce Insufficient liquidity
        uint256 supplyAmt = 1 ether;
        weth.approve(address(lending), supplyAmt);
        lending.supply(address(weth), supplyAmt, alice);

        // drain pool liquidity
        lending.setAvailableLiquidity(0);

        // compute availableBorrow for alice via call (use staticcall with pranked sender)
        vm.prank(alice);
        ( , , uint256 avail, ) = lending.getUserAccountData(alice);

        // Attempt to borrow should revert due to liquidity
        vm.prank(alice);
        vm.expectRevert("Insufficient liquidity");
        lending.borrow(address(usdc), 1, alice);
    }
}
