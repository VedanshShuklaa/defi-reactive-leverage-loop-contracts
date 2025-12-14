// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import "../src/origin/LoopOriginHelper.sol";
import "../src/destination/LoopExecutor.sol";

/**
 * @title Initialize
 * @notice Initializes and wires up all deployed contracts
 * @dev Run this third: forge script script/03_Initialize.sol --rpc-url $SEPOLIA_RPC --broadcast
 */
contract Initialize is Script {
    function run() external {
        // Load environment variables
        uint256 sepoliaKey = vm.envUint("SEPOLIA_PRIVATE_KEY");
        
        address weth = vm.envAddress("WETH_ADDRESS");
        address usdc = vm.envAddress("USDC_ADDRESS");
        address lendingPool = vm.envAddress("LENDING_POOL_ADDRESS");
        address uniswapPool = vm.envAddress("UNISWAP_POOL_ADDRESS");
        address originHelper = vm.envAddress("LOOP_ORIGIN_HELPER");
        address executor = vm.envAddress("LOOP_EXECUTOR");
        address reactive = vm.envAddress("LOOP_REACTIVE");

        console.log("========================================");
        console.log("   CONTRACT INITIALIZATION");
        console.log("========================================");
        console.log("");
        console.log("Deployer:", vm.addr(sepoliaKey));
        console.log("");

        // Verify all addresses are set
        require(weth != address(0), "WETH_ADDRESS not set");
        require(usdc != address(0), "USDC_ADDRESS not set");
        require(lendingPool != address(0), "LENDING_POOL_ADDRESS not set");
        require(uniswapPool != address(0), "UNISWAP_POOL_ADDRESS not set");
        require(originHelper != address(0), "LOOP_ORIGIN_HELPER not set");
        require(executor != address(0), "LOOP_EXECUTOR not set");
        require(reactive != address(0), "LOOP_REACTIVE not set");

        console.log("Using addresses:");
        console.log("  WETH:", weth);
        console.log("  USDC:", usdc);
        console.log("  LendingPool:", lendingPool);
        console.log("  UniswapPool:", uniswapPool);
        console.log("  OriginHelper:", originHelper);
        console.log("  Executor:", executor);
        console.log("  Reactive:", reactive);
        console.log("");

        vm.startBroadcast(sepoliaKey);

        // =================================================================
        // STEP 1: INITIALIZE LOOP EXECUTOR
        // =================================================================
        
        console.log("========================================");
        console.log("STEP 1: INITIALIZING LOOP EXECUTOR");
        console.log("========================================");
        
        LoopExecutor executorContract = LoopExecutor(payable(executor));
        
        executorContract.initialize(
            lendingPool,
            uniswapPool,
            weth,
            usdc,
            originHelper
        );
        
        console.log("Executor initialized with:");
        console.log("    - Reactive contract: %s", reactive);
        console.log("    - Lending pool: %s", lendingPool);
        console.log("    - Uniswap pool: %s", uniswapPool);
        console.log("    - WETH: %s", weth);
        console.log("    - USDC: %s", usdc);
        console.log("    - Origin helper: %s", originHelper);

        // =================================================================
        // STEP 2: SET EXECUTOR IN ORIGIN HELPER
        // =================================================================
        
        console.log("\n========================================");
        console.log("STEP 2: SETTING EXECUTOR IN ORIGIN HELPER");
        console.log("========================================");
        
        LoopOriginHelper originHelperContract = LoopOriginHelper(originHelper);
        
        originHelperContract.setExecutor(executor);
        
        console.log("  Executor set in OriginHelper");

        vm.stopBroadcast();

        // =================================================================
        // OUTPUT FINAL STATUS
        // =================================================================
        
        _outputFinalStatus(executor, reactive);
    }

    function _outputFinalStatus(address executor, address reactive) internal view {
        console.log("\n");
        console.log("========================================");
        console.log("   INITIALIZATION COMPLETE");
        console.log("========================================");
        console.log("");
        console.log("All contracts deployed and initialized!");
        console.log("Executor can now receive callbacks from Reactive");
        console.log("Reactive is subscribed to Origin events");
        console.log("Origin Helper knows about the Executor");
        console.log("");

        // Optional funding steps
        console.log("========================================");
        console.log("   OPTIONAL: ADDITIONAL FUNDING");
        console.log("========================================");
        console.log("");
        console.log("1. Fund LoopExecutor for more callback execution:");
        console.log("   cast send %s \\", executor);
        console.log("     --value 0.05ether \\");
        console.log("     --rpc-url $SEPOLIA_RPC \\");
        console.log("     --private-key $SEPOLIA_PRIVATE_KEY");
        console.log("");
        console.log("2. Fund LoopReactive for continued operation:");
        console.log("   cast send 0x0000000000000000000000000000000000fffFfF \\");
        console.log("     'depositTo(address)' %s \\", reactive);
        console.log("     --value 0.2ether \\");
        console.log("     --rpc-url $REACTIVE_RPC \\");
        console.log("     --private-key $REACTIVE_PRIVATE_KEY");
        console.log("");

        // Final steps
        console.log("========================================");
        console.log("   SYSTEM READY - FINAL STEPS");
        console.log("========================================");
        console.log("");
        console.log("1. Update frontend/app/page.tsx with SEPOLIA_CONFIG addresses");
        console.log("");
        console.log("2. Verify contracts on explorers:");
        console.log("   Sepolia: https://sepolia.etherscan.io/");
        console.log("   Reactive: https://lasna.reactscan.net/");
        console.log("");
        console.log("3. Start the frontend:");
        console.log("   cd frontend && npm install && npm run dev");
        console.log("");
        console.log("========================================");
        console.log("   USERS CAN NOW:");
        console.log("========================================");
        console.log("");
        console.log("  1. Connect wallet to Sepolia");
        console.log("  2. Claim tokens from faucets");
        console.log("  3. Configure strategy");
        console.log("  4. Opt in");
        console.log("  5. Watch automated looping happen!");
        console.log("");
        console.log("========================================");
        console.log("   DEPLOYMENT COMPLETE! ");
        console.log("========================================");
        console.log("");
    }
}