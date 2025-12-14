// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@reactive/abstract-base/AbstractReactive.sol";
import "@reactive/interfaces/IReactive.sol";


/**
 * @title LoopReactive
 * @notice Subscribes to OptedIn and LoopStepExecuted, orchestrates the loop
 */
contract LoopReactive is IReactive, AbstractReactive {
    uint256 private constant ORIGIN_CHAIN_ID = 11155111;
    uint256 private constant DEST_CHAIN_ID = 11155111;

    address private immutable originHelper;
    address private immutable executor;

    uint256 private constant OPTED_IN_TOPIC = uint256(keccak256("OptedIn(address,uint256,uint256,uint256,uint256,uint256,uint256)"));
    uint256 private constant STATE_UPDATED_TOPIC = uint256(keccak256("StateUpdated(address,uint256,uint256,uint256,uint256,uint256)"));

    struct UserStrategy {
        uint256 targetLTVBps;
        uint256 stopLossLTVBps;
        uint256 minLiquidityUSDC;
        uint256 borrowStepUSDC;
        uint256 maxSlippageBps;
        bool active;
        bool exists;
    }

    mapping(address => UserStrategy) public userStrategies;

    event Debug(string tag, address user, uint256 val);

    constructor(address _service, address _originHelper, address _executor) payable AbstractReactive() {
        service = ISystemContract(payable(_service));
        originHelper = _originHelper;
        executor = _executor;
    }

    function setupSubscriptions() external {
        require(!vm, "runtime only");

        service.subscribe(ORIGIN_CHAIN_ID, originHelper, OPTED_IN_TOPIC, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE);
        service.subscribe(ORIGIN_CHAIN_ID, originHelper, STATE_UPDATED_TOPIC, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE);
    }

    function react(LogRecord calldata log) external override vmOnly {
        address user = address(uint160(log.topic_1));
        uint256 topic0 = log.topic_0;

        if (topic0 == OPTED_IN_TOPIC) {
            _onOptIn(user, log.data);
            return;
        }

        if (topic0 == STATE_UPDATED_TOPIC) {
            _onStateUpdated(user, log.data);
            return;
        }

        // ignore other events
    }

    function _onOptIn(address user, bytes calldata data) internal {
        // decode non-indexed args: (initialCollateral, targetLTV, stopLoss, borrowStep, minLiquidity, maxSlippage)
        (
            uint256 initialCollateral,
            uint256 targetLTV,
            uint256 stopLoss,
            uint256 borrowStep,
            uint256 minLiquidity,
            uint256 maxSlippage
        ) = abi.decode(data, (uint256, uint256, uint256, uint256, uint256, uint256));

        userStrategies[user] = UserStrategy({
            targetLTVBps: targetLTV,
            stopLossLTVBps: stopLoss,
            minLiquidityUSDC: minLiquidity,
            borrowStepUSDC: borrowStep,
            maxSlippageBps: maxSlippage,
            active: true,
            exists: true
        });

        emit Debug("OPTED_IN_CACHE", user, targetLTV);

        // Request an initial state snapshot from origin so we can compute safe borrow/minOut
        emit Callback(ORIGIN_CHAIN_ID, originHelper, 0.0005 ether, abi.encodeWithSignature("emitState(address)", user));
    }

    function _onStateUpdated(address user, bytes calldata data) internal {
        UserStrategy memory s = userStrategies[user];
        if (!s.exists || !s.active) {
            emit Debug("STATE_IGNORED_NO_STRAT", user, 0);
            return;
        }

        (uint256 collateral, uint256 debt, uint256 currentLTV, uint256 availableLiquidity, uint256 oraclePrice) = abi.decode(data, (uint256, uint256, uint256, uint256, uint256));

        emit Debug("STATE_RECV", user, currentLTV);

        // STOP LOSS
        if (currentLTV >= s.stopLossLTVBps) {
            emit Debug("STOP_LOSS", user, currentLTV);
            _stopLoop(user, "STOP_LOSS");
            return;
        }

        // TARGET REACHED
        if (currentLTV >= s.targetLTVBps) {
            emit Debug("TARGET_REACHED", user, currentLTV);
            _stopLoop(user, "TARGET_REACHED");
            return;
        }

        // LIQUIDITY
        if (availableLiquidity < s.minLiquidityUSDC) {
            emit Debug("LOW_LIQUIDITY", user, availableLiquidity);
            _stopLoop(user, "LOW_LIQUIDITY");
            return;
        }

        // Compute borrow amount (respecting available liquidity and target)
        uint256 borrowAmount = _calculateBorrowAmount(collateral, debt, currentLTV, availableLiquidity, s.targetLTVBps, s.borrowStepUSDC, oraclePrice);
        if (borrowAmount == 0) {
            emit Debug("BORROW_ZERO", user, 0);
            _stopLoop(user, "NO_BORROW_POSSIBLE");
            return;
        }

        uint256 minOut = _calculateMinOutput(borrowAmount, oraclePrice, s.maxSlippageBps);

        emit Debug("EXECUTE_STEP", user, borrowAmount);

        // Issue callback to executor to run exactly one step
        emit Callback(DEST_CHAIN_ID, executor, 0.002 ether, abi.encodeWithSignature("executeStep(address,uint256,uint256)", user, borrowAmount, minOut));
    }

    function _stopLoop(address user, string memory reason) internal {
        userStrategies[user].active = false;
        emit Callback(DEST_CHAIN_ID, executor, 0.001 ether, abi.encodeWithSignature("completeLoop(address,string)", user, reason));
        emit Debug("STOPPED", user, 0);
    }

    function _calculateBorrowAmount(
        uint256 collateral,
        uint256 debt,
        uint256 currentLTV,
        uint256 availableLiquidity,
        uint256 targetLTV,
        uint256 borrowStep,
        uint256 oraclePrice
    ) internal pure returns (uint256) {
        if (currentLTV >= targetLTV) return 0;

        uint256 stepAmount = borrowStep;
        if (stepAmount > availableLiquidity) stepAmount = availableLiquidity;

        if (oraclePrice == 0) return 0; // defensive

        // collateral is in asset units (assumed 18), oraclePrice in 8, targetLTV in bps
        uint256 collateralValue = (collateral * oraclePrice) / 1e8; // value with 18 decimals
        uint256 maxTotalDebt = (collateralValue * targetLTV) / 10000; // in USDC (scaled)

        if (debt + stepAmount > maxTotalDebt) {
            stepAmount = maxTotalDebt > debt ? maxTotalDebt - debt : 0;
        }

        return stepAmount;
    }

    function _calculateMinOutput(uint256 borrowAmount, uint256 oraclePrice, uint256 maxSlippageBps) internal pure returns (uint256) {
        if (oraclePrice == 0) return 0;
        // borrowAmount: USDC (6), oraclePrice: (8), want WETH (18)
        // expectedOut = borrowAmount * (1e18) / (oraclePrice / 1e8) -> simplified as below
        uint256 expectedOut = (borrowAmount * 1e18 * 1e8) / (oraclePrice * 1e6);
        uint256 minOut = (expectedOut * (10000 - maxSlippageBps)) / 10000;
        return minOut;
    }

    receive() external payable override(AbstractPayer, IPayer) {}
}
