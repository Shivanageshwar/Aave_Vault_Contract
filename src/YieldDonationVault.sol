// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ERC4626} from "@openzeppelin/contracts/token/ERC20/extensions/ERC4626.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {IWETH} from "./interfaces/IWETH.sol";
import {AaveStrategy} from "./AaveStrategy.sol";

contract YieldDonationVault is ERC4626, ReentrancyGuard {
    using SafeERC20 for IERC20;

    error TransferFailed();
    error WithdrawalAmountMismatch();
    error MustSendETH();

    AaveStrategy public immutable strategy;
    IWETH public immutable weth;

    constructor(
        address _weth,
        AaveStrategy _strategy,
        string memory name_,
        string memory symbol_
    ) ERC20(name_, symbol_) ERC4626(IERC20(_weth)) {
        weth = IWETH(_weth);
        strategy = _strategy;
    }

    function totalAssets() public view override returns (uint256) {
        return strategy.totalAssets();
    }

    function _deposit(
        address caller,
        address receiver,
        uint256 assets,
        uint256 shares
    ) internal override nonReentrant {
        if (caller != address(this)) {
            // Transfer assets to vault first
            IERC20(asset()).safeTransferFrom(caller, address(this), assets);
        }
        // Mint shares
        _mint(receiver, shares);

        // Send WETH to strategy

        IERC20(asset()).safeTransfer(address(strategy), assets);
        // Invest in strategy
        strategy.invest(assets);
    }

    function _withdraw(
        address /*caller*/,
        address receiver,
        address owner,
        uint256 assets,
        uint256 shares
    ) internal override nonReentrant {
        // Burn shares
        _burn(owner, shares);

        // Withdraw from strategy
        uint256 withdrawn = strategy.withdraw(assets);
        if (withdrawn != assets) {
            revert WithdrawalAmountMismatch();
        }
        // Transfer assets to receiver
        IERC20(asset()).safeTransfer(receiver, assets);
    }

    function harvest() external nonReentrant {
        strategy.harvest();
    }

    receive() external payable {
        uint256 amount = msg.value;
        weth.deposit{value: amount}();
        uint256 shares = previewDeposit(amount);
        _deposit(address(this), msg.sender, amount, shares);
    }

    // Allow depositing ETH by wrapping to WETH
    function depositETH() public payable {
        if (msg.value <= 0) {
            revert MustSendETH();
        }
        // Now deposit the WETH
        uint256 shares = previewDeposit(msg.value);
        // Wrap to WETH (external)
        weth.deposit{value: msg.value}();

        _deposit(address(this), msg.sender, msg.value, shares);
    }
}
