// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import "../src/reactive/LoopReactive.sol";

/**
 * @title DeployLASNA
 * @notice Deploys LoopReactive contract on LASNA and sets up subscriptions
 * @dev Run this second: forge script script/02_DeployLASNA.sol --rpc-url $REACTIVE_RPC --broadcast
 */
contract DeployLASNA is Script {
    // Deployed address
    address public reactive;

    function run() external {
        // Load environment variables
        uint256 reactiveKey = vm.envUint("REACTIVE_PRIVATE_KEY");
        address originHelper = vm.envAddress("LOOP_ORIGIN_HELPER");
        address executor = vm.envAddress("LOOP_EXECUTOR");
        address systemContract = 0x0000000000000000000000000000000000fffFfF;

        console.log("========================================");
        console.log("   LASNA DEPLOYMENT");
        console.log("========================================");
        console.log("");
        console.log("Deployer:", vm.addr(reactiveKey));
        console.log("System Contract:", systemContract);
        console.log("Origin Helper (Sepolia):", originHelper);
        console.log("Executor (Sepolia):", executor);
        console.log("");

        require(originHelper != address(0), "LOOP_ORIGIN_HELPER not set in .env");
        require(executor != address(0), "LOOP_EXECUTOR not set in .env");

        vm.startBroadcast(reactiveKey);

        // =================================================================
        // STEP 1: DEPLOY LOOP REACTIVE
        // =================================================================
        
        console.log("========================================");
        console.log("STEP 1: DEPLOYING LOOP REACTIVE");
        console.log("========================================");
        
        LoopReactive reactiveContract = new LoopReactive{value: 0.5 ether}(
            systemContract,
            originHelper,
            executor
        );
        reactive = address(reactiveContract);
        
        console.log("  LoopReactive:", reactive);
        console.log("  Initial funding: 0.5 ETH");

        // =================================================================
        // OUTPUT DEPLOYMENT ADDRESSES
        // =================================================================
        
        _outputAddresses();
    }

    function _outputAddresses() internal view {
        console.log("\n");
        console.log("========================================");
        console.log("   LASNA DEPLOYMENT COMPLETE");
        console.log("========================================");
        console.log("");

        // .env format
        console.log("=== COPY TO .env FILE ===");
        console.log("");
        console.log("LOOP_REACTIVE=%s", reactive);
        console.log("");

        // JSON format
        console.log("=== COPY TO addresses.json ===");
        console.log("");
        console.log("{");
        console.log('  "lasna": {');
        console.log('    "LOOP_REACTIVE": "%s"', reactive);
        console.log('  }');
        console.log("}");
        console.log("");

        // Combined JSON format
        console.log("=== COMPLETE addresses.json (merge with Sepolia) ===");
        console.log("");
        console.log("{");
        console.log('  "sepolia": {');
        console.log('    "weth": "...",');
        console.log('    "usdc": "...",');
        console.log('    "oracle": "...",');
        console.log('    "lendingPool": "...",');
        console.log('    "uniswapPool": "...",');
        console.log('    "loopOriginHelper": "...",');
        console.log('    "loopExecutor": "..."');
        console.log('  },');
        console.log('  "lasna": {');
        console.log('    "loopReactive": "%s"', reactive);
        console.log('  }');
        console.log("}");
        console.log("");

        // Next steps
        console.log("========================================");
        console.log("   NEXT STEPS");
        console.log("========================================");
        console.log("");
        console.log("1. Save LOOP_REACTIVE address to your .env file");
        console.log("");
        console.log("2. Run the initialization script:");
        console.log("   forge script script/03_Initialize.sol --rpc-url $SEPOLIA_RPC --broadcast");
        console.log("");
        console.log("3. Verify contract on Reactive:");
        console.log("   https://lasna.reactscan.net/address/%s", reactive);
        console.log("");
        console.log("========================================");
    }
}