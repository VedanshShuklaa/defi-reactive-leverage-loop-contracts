// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/**
 * @title LoopExecutor
 * @notice Receives callbacks from Reactive, executes loop steps, emits events
 */
contract LoopExecutor {
    address public immutable callbackProxy; // the proxy that will call this contract (Reactive's callback-proxy)
    address public originHelper;

    address public lendingPool;
    address public swapRouter;
    address public weth;
    address public usdc;

    event LoopStepTelemetry(address indexed user, uint256 borrowed, uint256 supplied, uint256 newLTV);
    event LoopCompleted(address indexed user, string reason);
    event DBG(string tag);

    modifier onlyReactive() {
        require(msg.sender == callbackProxy, "only callback proxy");
        _;
    }

    constructor(address _callbackProxy) payable {
        require(_callbackProxy != address(0), "zero callback proxy");
        callbackProxy = _callbackProxy;
    }

    function initialize(
        address _lendingPool,
        address _swapRouter,
        address _weth,
        address _usdc,
        address _originHelper
    ) external {
        require(lendingPool == address(0), "already init");
        lendingPool = _lendingPool;
        swapRouter = _swapRouter;
        weth = _weth;
        usdc = _usdc;
        originHelper = _originHelper;
    }

    /**
     * Execute exactly one loop step: borrow (on behalf of user) -> swap -> supply
     * After success, request origin to emit StateUpdated(user) so Reactive can re-evaluate.
     */
    function executeStep(address user, uint256 borrowAmount, uint256 minCollateralOut) external onlyReactive {
        require(borrowAmount > 0, "zero borrow");

        // 1) Borrow USDC to user's account (using lendingPool interface assumed)
        (bool ok1, ) = lendingPool.call(
            abi.encodeWithSignature("borrow(address,uint256,address)", usdc, borrowAmount, user)
        );
        require(ok1, "borrow failed");

        // 2) Swap USDC -> WETH via swapRouter (assumed to return uint256 amount)
        IERC20(usdc).approve(swapRouter, borrowAmount);
        (bool ok2, bytes memory ret) = swapRouter.call(
            abi.encodeWithSignature("swapExactInput(address,address,uint256,uint256)", usdc, weth, borrowAmount, minCollateralOut)
        );
        require(ok2, "swap failed");
        uint256 received = abi.decode(ret, (uint256));

        // 3) Supply WETH back for user
        IERC20(weth).approve(lendingPool, received);
        (bool ok3, ) = lendingPool.call(
            abi.encodeWithSignature("supply(address,uint256,address)", weth, received, user)
        );
        require(ok3, "supply back failed");

        // 4) Telemetry: read user state to emit local telemetry
        uint256 collateral = 0;
        uint256 debt = 0;
        uint256 ltv = 0;
        {
            (bool sOk, bytes memory d) = lendingPool.staticcall(abi.encodeWithSignature("getUserAccountData(address)", user));
            if (sOk && d.length > 0) {
                (uint256 c, uint256 dd,, uint256 l) = abi.decode(d, (uint256, uint256, uint256, uint256));
                collateral = c; debt = dd; ltv = l;
            }
        }

        emit LoopStepTelemetry(user, borrowAmount, received, ltv);

        // 5) Ask origin to emit authoritative state for next Reactive evaluation
        (bool retOk, ) = originHelper.call(abi.encodeWithSignature("emitState(address)", user));
        require(retOk, "origin emitState failed");
    }

    /**
     * Called by Reactive to terminate/pause a user's strategy
     */
    function completeLoop(address user, string calldata reason) external onlyReactive {
        // deactivate strategy at origin
        (bool ok, ) = originHelper.call(abi.encodeWithSignature("deactivateStrategy(address)", user));
        require(ok, "deactivate failed");
        emit LoopCompleted(user, reason);
    }

    /**
     * Emergency unwind (keeps simple semantics). Callable by Reactive.
     */
    function safeUnwind(address user) external onlyReactive {
        // read user
        (bool ok1, bytes memory d) = lendingPool.staticcall(abi.encodeWithSignature("getUserAccountData(address)", user));
        require(ok1, "read failed");
        (uint256 collateral, uint256 debt, , ) = abi.decode(d, (uint256, uint256, uint256, uint256));

        if (debt == 0) {
            emit LoopCompleted(user, "no debt");
            return;
        }

        uint256 withdrawAmount = collateral / 2;
        (bool ok2, ) = lendingPool.call(abi.encodeWithSignature("withdraw(address,uint256,address)", weth, withdrawAmount, address(this)));
        require(ok2, "withdraw failed");

        IERC20(weth).approve(swapRouter, withdrawAmount);
        (bool ok3, bytes memory ret) = swapRouter.call(abi.encodeWithSignature("swapExactInput(address,address,uint256,uint256)", weth, usdc, withdrawAmount, 0));
        require(ok3, "swap failed");
        uint256 usdcReceived = abi.decode(ret, (uint256));

        uint256 repayAmount = usdcReceived > debt ? debt : usdcReceived;
        IERC20(usdc).approve(lendingPool, repayAmount);
        (bool ok4, ) = lendingPool.call(abi.encodeWithSignature("repay(address,uint256,address)", usdc, repayAmount, user));
        require(ok4, "repay failed");

        emit LoopCompleted(user, "emergency unwind");

        // update origin state
        (bool retOk, ) = originHelper.call(abi.encodeWithSignature("emitState(address)", user));
        require(retOk, "origin emitState failed");
    }

    receive() external payable {}
}
