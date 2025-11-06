// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {IAavePool} from "./interfaces/IAavePool.sol";
import {IWETH} from "./interfaces/IWETH.sol";

contract AaveStrategy is ReentrancyGuard {
    using SafeERC20 for IERC20;

    error DonationAddressCannotBeZero();
    error AmountMustBeGreaterThanZero();
    error ApproveFailed();
    error InsufficientInvestedAmount();
    error TransferFailed();

    IAavePool public immutable pool;
    IWETH public immutable weth;
    IERC20 public immutable aToken;
    address public immutable donationAddress;

    uint256 public totalInvested;
    uint256 public totalWithdrawn;

    constructor(
        address _pool,
        address _weth,
        address _aToken,
        address _donationAddress
    ) {
        if (_donationAddress == address(0)) {
            revert DonationAddressCannotBeZero();
        }
        pool = IAavePool(_pool);
        weth = IWETH(_weth);
        aToken = IERC20(_aToken);
        donationAddress = _donationAddress;
    }

    function invest(uint256 amount) external nonReentrant {
        if (amount <= 0) {
            revert AmountMustBeGreaterThanZero();
        }
        // Assume vault transfers WETH to this contract first
        if (!weth.approve(address(pool), amount)) {
            revert ApproveFailed();
        }
        totalInvested += amount;
        pool.supply(address(weth), amount, address(this), 0);
    }

    function withdraw(uint256 amount) external nonReentrant returns (uint256) {
        if (amount > totalInvested) {
            revert InsufficientInvestedAmount();
        }
        totalInvested -= amount;
        totalWithdrawn += amount;
        uint256 withdrawn = pool.withdraw(address(weth), amount, address(this));

        // Transfer back to vault (msg.sender assumed vault)
        if (!weth.transfer(msg.sender, withdrawn)) {
            revert TransferFailed();
        }
        return withdrawn;
    }

    function harvest() external nonReentrant {
        uint256 currentBalance = aToken.balanceOf(address(this));
        if (currentBalance > totalInvested) {
            uint256 yield = currentBalance - totalInvested;
            uint256 withdrawn = pool.withdraw(
                address(weth),
                yield,
                address(this)
            );
            if (!weth.transfer(donationAddress, withdrawn)) {
                revert TransferFailed();
            }
        }
    }

    function totalAssets() external view returns (uint256) {
        return aToken.balanceOf(address(this));
    }
}
