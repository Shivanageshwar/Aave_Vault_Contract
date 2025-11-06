// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {Script} from "forge-std/Script.sol";
import {AaveStrategy} from "../src/AaveStrategy.sol";
import {YieldDonationVault} from "../src/YieldDonationVault.sol";

contract Deploy is Script {
    function run() external {
        vm.startBroadcast();

        // Addresses for mainnet (example, replace with actual)
        address aavePool = 0x87870bCd3C6e2C1B8e3E4f9eB4dCB7e8e5F6A7B8; // Placeholder
        address weth = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2; // WETH on mainnet
        address aToken = 0x4d5F47FA6A74757f35C14fD3a6Ef8E3C9BC514E8; // aWETH on mainnet
        address donationAddress = 0x1234567890123456789012345678901234567890; // Example donation address

        AaveStrategy strategy = new AaveStrategy(
            aavePool,
            weth,
            aToken,
            donationAddress
        );
        new YieldDonationVault(weth, strategy, "Yield Donation Vault", "YDV");

        vm.stopBroadcast();
    }
}
