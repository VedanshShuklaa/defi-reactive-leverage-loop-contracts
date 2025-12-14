// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";

contract LoopOriginHelper {
    struct Strategy {
        uint256 targetLTVBps;
        uint256 stopLossLTVBps;
        uint256 minLiquidityUSDC;
        uint256 borrowStepUSDC;
        uint256 maxSlippageBps;
        bool active;
        bool exists;
    }

    mapping(address => Strategy) public strategies;

    address public immutable lendingPool;
    address public immutable uniswapPool;
    address public immutable oracle;
    address public immutable weth;
    address public immutable usdc;

    address public executor; // set once

    // Events that Reactive should subscribe to (only these)
    event OptedIn(
        address indexed user,
        uint256 initialCollateral,
        uint256 targetLTV,
        uint256 stopLoss,
        uint256 borrowStep,
        uint256 minLiquidity,
        uint256 maxSlippage
    );

    event StateUpdated(
        address indexed user,
        uint256 collateral,
        uint256 debt,
        uint256 currentLTV,
        uint256 availableLiquidity,
        uint256 oraclePrice
    );

    // Debug events (can be kept in debug builds)
    event DBG_STRATEGY(address user, uint256 targetLTV, uint256 borrowStep, uint256 maxSlippage);
    event DBG(string tag);

    constructor(
        address _lendingPool,
        address _uniswapPool,
        address _oracle,
        address _weth,
        address _usdc
    ) {
        lendingPool = _lendingPool;
        uniswapPool = _uniswapPool;
        oracle = _oracle;
        weth = _weth;
        usdc = _usdc;
    }

    modifier onlyExecutor() {
        require(msg.sender == executor, "Only executor");
        _;
    }

    function setExecutor(address _executor) external {
        require(executor == address(0), "executor already set");
        require(_executor != address(0), "zero executor");
        executor = _executor;
    }

    /**
     * User supplies collateral and opts in with their strategy (immutable for the run)
     */
    function optIn(
        uint256 initialCollateral,
        uint256 targetLTV,
        uint256 stopLoss,
        uint256 borrowStep,
        uint256 minLiquidity,
        uint256 maxSlippage
    ) external {
        require(initialCollateral > 0, "Zero collateral");
        require(!strategies[msg.sender].active, "Already opted in");

        _validateStrategyParams(targetLTV, stopLoss, borrowStep, minLiquidity, maxSlippage);

        // Transfer & supply collateral; rely on lendingPool to credit user
        IERC20(weth).transferFrom(msg.sender, address(this), initialCollateral);
        IERC20(weth).approve(lendingPool, initialCollateral);

        (bool success, ) = lendingPool.call(
            abi.encodeWithSignature(
                "supply(address,uint256,address)",
                weth,
                initialCollateral,
                msg.sender
            )
        );
        require(success, "supply failed");

        strategies[msg.sender] = Strategy({
            targetLTVBps: targetLTV,
            stopLossLTVBps: stopLoss,
            minLiquidityUSDC: minLiquidity,
            borrowStepUSDC: borrowStep,
            maxSlippageBps: maxSlippage,
            active: true,
            exists: true
        });

        emit OptedIn(msg.sender, initialCollateral, targetLTV, stopLoss, borrowStep, minLiquidity, maxSlippage);
        emit DBG("OPT_IN_EMITTED");
    }

    /**
     * Emit an authoritative StateUpdated snapshot for `user`.
     * Callable by executor (and for convenience left public). Must never revert on missing external data.
     */
    function emitState(address user) public {
        // If strategy not active, still emit snapshot so Reactive sees paused state (and can ignore)
        Strategy memory s = strategies[user];
        if (!s.exists) {
            // No strategy — emit zeros so Reactive ignores
            emit StateUpdated(user, 0, 0, 0, 0, 0);
            emit DBG("EMIT_STATE_NO_STRATEGY");
            return;
        }

        // Read user account data from lending pool (defensive)
        uint256 collateral = 0;
        uint256 debt = 0;
        uint256 currentLTV = 0;
        {
            (bool ok, bytes memory ret) = lendingPool.staticcall(
                abi.encodeWithSignature("getUserAccountData(address)", user)
            );
            if (ok && ret.length > 0) {
                (uint256 c, uint256 d, , uint256 ltv) = abi.decode(ret, (uint256, uint256, uint256, uint256));
                collateral = c;
                debt = d;
                currentLTV = ltv;
            }
        }

        // available liquidity
        uint256 liquidity = 0;
        {
            (bool ok, bytes memory ret) = lendingPool.staticcall(abi.encodeWithSignature("availableLiquidity()"));
            if (ok && ret.length > 0) {
                liquidity = abi.decode(ret, (uint256));
            }
        }

        // oracle price (defensive)
        uint256 price = 0;
        {
            (bool ok, bytes memory ret) = oracle.staticcall(abi.encodeWithSignature("getPrice()"));
            if (ok && ret.length > 0) {
                price = abi.decode(ret, (uint256));
            }
        }

        emit StateUpdated(user, collateral, debt, currentLTV, liquidity, price);
    }

    /**
     * Called by executor to deactivate strategy (when loop completed/paused)
     */
    function deactivateStrategy(address user) external onlyExecutor {
        strategies[user].active = false;
        emit DBG("STRATEGY_DEACTIVATED");
    }

    function getUserAccountData(address user) external view returns (uint256,uint256,uint256,uint256) {
        (bool ok, bytes memory ret) = lendingPool.staticcall(
            abi.encodeWithSignature("getUserAccountData(address)", user)
        );
        require(ok, "read failed");
        return abi.decode(ret, (uint256, uint256, uint256, uint256));
    }

    function _validateStrategyParams(
        uint256 targetLTV,
        uint256 stopLoss,
        uint256 borrowStep,
        uint256 minLiquidity,
        uint256 maxSlippage
    ) private pure {
        require(targetLTV >= 1000 && targetLTV <= 8000, "invalid target");
        require(stopLoss >= 8000 && stopLoss <= 9500, "invalid stopLoss");
        require(targetLTV < stopLoss, "target >= stopLoss");
        require(borrowStep >= 10e6 && borrowStep <= 1000e6, "invalid borrowStep");
        require(minLiquidity >= 100e6, "min liquidity too low");
        require(maxSlippage > 0 && maxSlippage <= 500, "invalid slippage");
    }
}