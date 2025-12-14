// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import "../src/mocks/MockTokens.sol";
import "../src/mocks/MockLendingPool.sol";
import "../src/mocks/MockUniswapPool.sol";
import "../src/mocks/MockOracle.sol";
import "../src/origin/LoopOriginHelper.sol";
import "../src/destination/LoopExecutor.sol";

/**
 * @title DeploySepolia
 * @notice Deploys all Sepolia contracts (mocks, origin, executor)
 * @dev Run this first: forge script script/01_DeploySepolia.sol --rpc-url $SEPOLIA_RPC --broadcast --verify
 */
contract DeploySepolia is Script {
    // Deployed addresses
    address public weth;
    address public usdc;
    address public oracle;
    address public lendingPool;
    address public uniswapPool;
    address public originHelper;
    address public executor;

    function run() external {
        // Load environment variables
        uint256 sepoliaKey = vm.envUint("SEPOLIA_PRIVATE_KEY");
        address callbackProxy = vm.envAddress("SEPOLIA_CALLBACK_PROXY");

        console.log("========================================");
        console.log("   SEPOLIA DEPLOYMENT");
        console.log("========================================");
        console.log("");
        console.log("Deployer:", vm.addr(sepoliaKey));
        console.log("Callback Proxy:", callbackProxy);
        console.log("");

        vm.startBroadcast(sepoliaKey);

        // =================================================================
        // STEP 1: DEPLOY TOKENS
        // =================================================================
        
        console.log("========================================");
        console.log("STEP 1: DEPLOYING TOKENS");
        console.log("========================================");
        
        MockWETH wethContract = new MockWETH();
        MockUSDC usdcContract = new MockUSDC();
        weth = address(wethContract);
        usdc = address(usdcContract);
        
        console.log("  WETH:", weth);
        console.log("  USDC:", usdc);

        // =================================================================
        // STEP 2: MINT TOKENS
        // =================================================================
        
        console.log("\n========================================");
        console.log("STEP 2: MINTING TOKENS");
        console.log("========================================");
        
        wethContract.faucet(500 ether);
        usdcContract.faucet(1_000_000e6);
        usdcContract.faucet(1_000_000e6);
        
        console.log("  Minted 500 WETH");
        console.log("  Minted 2M USDC");

        // =================================================================
        // STEP 3: DEPLOY MOCK PROTOCOLS
        // =================================================================
        
        console.log("\n========================================");
        console.log("STEP 3: DEPLOYING MOCK PROTOCOLS");
        console.log("========================================");
        
        MockLendingPool lendingPoolContract = new MockLendingPool(weth, usdc);
        MockUniswapPool uniswapPoolContract = new MockUniswapPool(weth, usdc);
        MockOracle oracleContract = new MockOracle();
        
        lendingPool = address(lendingPoolContract);
        uniswapPool = address(uniswapPoolContract);
        oracle = address(oracleContract);
        
        console.log("  LendingPool:", lendingPool);
        console.log("  UniswapPool:", uniswapPool);
        console.log("  Oracle:", oracle);

        // =================================================================
        // STEP 4: FUND PROTOCOLS
        // =================================================================
        
        console.log("\n========================================");
        console.log("STEP 4: FUNDING PROTOCOLS");
        console.log("========================================");
        
        usdcContract.transfer(lendingPool, 1_000_000e6);
        wethContract.transfer(uniswapPool, 500 ether);
        usdcContract.transfer(uniswapPool, 1_000_000e6);
        
        console.log("  Funded LendingPool: 1M USDC");
        console.log("  Funded UniswapPool: 500 WETH + 1M USDC");

        // Verify funding
        require(usdcContract.balanceOf(lendingPool) >= 1_000_000e6, "LP USDC not funded");
        require(wethContract.balanceOf(uniswapPool) >= 500 ether, "DEX WETH not funded");
        require(usdcContract.balanceOf(uniswapPool) >= 1_000_000e6, "DEX USDC not funded");
        console.log("   Funding verified!");

        // =================================================================
        // STEP 5: DEPLOY LOOP ORIGIN HELPER
        // =================================================================
        
        console.log("\n========================================");
        console.log("STEP 5: DEPLOYING LOOP ORIGIN HELPER");
        console.log("========================================");
        
        LoopOriginHelper originHelperContract = new LoopOriginHelper(
            lendingPool,
            uniswapPool,
            oracle,
            weth,
            usdc
        );
        originHelper = address(originHelperContract);
        
        console.log("  LoopOriginHelper:", originHelper);

        // =================================================================
        // STEP 6: DEPLOY LOOP EXECUTOR
        // =================================================================
        
        console.log("\n========================================");
        console.log("STEP 6: DEPLOYING LOOP EXECUTOR");
        console.log("========================================");
        
        LoopExecutor executorContract = new LoopExecutor{value: 0.01 ether}(callbackProxy);
        executor = address(executorContract);
        
        console.log("  LoopExecutor:", executor);
        console.log("  Initial funding: 0.01 ETH");

        vm.stopBroadcast();

        // =================================================================
        // OUTPUT DEPLOYMENT ADDRESSES
        // =================================================================
        
        _outputAddresses();
    }

    function _outputAddresses() internal view {
        console.log("\n");
        console.log("========================================");
        console.log("   SEPOLIA DEPLOYMENT COMPLETE");
        console.log("========================================");
        console.log("");

        // .env format
        console.log("=== COPY TO .env FILE ===");
        console.log("");
        console.log("WETH_ADDRESS=%s", weth);
        console.log("USDC_ADDRESS=%s", usdc);
        console.log("ORACLE_ADDRESS=%s", oracle);
        console.log("LENDING_POOL_ADDRESS=%s", lendingPool);
        console.log("UNISWAP_POOL_ADDRESS=%s", uniswapPool);
        console.log("LOOP_ORIGIN_HELPER=%s", originHelper);
        console.log("LOOP_EXECUTOR=%s", executor);
        console.log("");

        // JSON format
        console.log("=== COPY TO addresses.json ===");
        console.log("");
        console.log("{");
        console.log('  "sepolia": {');
        console.log('    "weth": "%s",', weth);
        console.log('    "usdc": "%s",', usdc);
        console.log('    "oracle": "%s",', oracle);
        console.log('    "lendingPool": "%s",', lendingPool);
        console.log('    "uniswapPool": "%s",', uniswapPool);
        console.log('    "loopOriginHelper": "%s",', originHelper);
        console.log('    "loopExecutor": "%s"', executor);
        console.log('  }');
        console.log("}");
        console.log("");

        // Next steps
        console.log("========================================");
        console.log("   NEXT STEPS");
        console.log("========================================");
        console.log("");
        console.log("1. Save the addresses above to your .env file");
        console.log("");
        console.log("2. Run the LASNA deployment script:");
        console.log("   forge script script/02_DeployLASNA.sol --rpc-url $REACTIVE_RPC --broadcast");
        console.log("");
        console.log("3. Verify contracts on Sepolia:");
        console.log("   https://sepolia.etherscan.io/address/%s", originHelper);
        console.log("");
        console.log("========================================");
    }
}